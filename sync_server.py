#!/usr/bin/env python3
# sync_server.py — сервер синхронизации Aquarium Journal (v2).
# Только стандартная библиотека Python 3.8+.
# Запуск: python3 sync_server.py --port 8765 --token ТОКЕН --data data.json
#
# Эндпоинты:
#   GET  /              — проверка живости (без токена)
#   GET  /sync/version  — текущая ревизия (дёшево, для частого опроса)
#   GET  /sync/pull     — полный bundle
#   POST /sync/push     — слияние bundle (LWW по updated_at)

import argparse
import hmac
import json
import os
import shutil
import tempfile
import threading
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOCK = threading.Lock()
CONFIG = None
BUNDLE = None
REVISION = 0


def log(msg):
    print('[%s] %s' % (datetime.now().strftime('%H:%M:%S'), msg), flush=True)


def short_dev(v):
    return str(v or '?')[:8]


def row_ts(row):
    v = row.get('updated_at')
    if isinstance(v, (int, float)):
        return float(v)
    if isinstance(v, str):
        try:
            return datetime.fromisoformat(v.replace('Z', '+00:00')).timestamp()
        except ValueError:
            return 0.0
    return 0.0


def count_rows(bundle):
    return sum(len(v) for v in bundle.values() if isinstance(v, list))


def load_state():
    global BUNDLE, REVISION
    if not os.path.exists(CONFIG.data):
        return
    try:
        with open(CONFIG.data, 'r', encoding='utf-8') as f:
            BUNDLE = json.load(f)
        REVISION = int(BUNDLE.get('revision', 0))
    except (json.JSONDecodeError, OSError, ValueError) as e:
        log('ОШИБКА чтения %s: %s' % (CONFIG.data, e))
        BUNDLE = None
        REVISION = 0


def save_state():
    BUNDLE['revision'] = REVISION
    path = os.path.abspath(CONFIG.data)
    if os.path.exists(path):
        shutil.copy2(path, path + '.bak')
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), suffix='.tmp')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as f:
            json.dump(BUNDLE, f, ensure_ascii=False)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.remove(tmp)


def merge_bundles(stored, incoming):
    out = dict(stored)
    added = updated = 0
    for table, rows in incoming.items():
        if table == 'revision':
            continue
        if not isinstance(rows, list):
            out[table] = rows
            continue
        current = {}
        for r in out.get(table, []):
            if isinstance(r, dict) and r.get('id'):
                current[r['id']] = r
        for row in rows:
            if not isinstance(row, dict):
                continue
            rid = row.get('id')
            if not rid:
                continue
            old = current.get(rid)
            if old is None:
                current[rid] = row
                added += 1
            elif row_ts(row) > row_ts(old):
                current[rid] = row
                updated += 1
        out[table] = list(current.values())
    out['format'] = 1
    return out, added, updated


class Handler(BaseHTTPRequestHandler):

    def client_ip(self):
        return self.client_address[0]

    def dev_id(self):
        return self.headers.get('X-Device-Id', '?')

    def _send(self, code, obj):
        data = json.dumps(obj, ensure_ascii=False).encode('utf-8')
        self.send_response(code)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _auth(self):
        hdr = self.headers.get('Authorization', '')
        if not hmac.compare_digest(hdr, 'Bearer ' + CONFIG.token):
            log('ОТКАЗ  %s  неверный токен (%s)' % (self.client_ip(), self.path))
            self._send(401, {'error': 'unauthorized'})
            return False
        return True

    def do_GET(self):
        if self.path == '/':
            self._send(200, {'ok': True, 'service': 'aquarium-sync', 'revision': REVISION})
            return
        if self.path == '/sync/version':
            if not self._auth():
                return
            if CONFIG.verbose:
                log('ВЕРС  %s  dev=%s  rev=%d' % (
                    self.client_ip(), short_dev(self.dev_id()), REVISION))
            self._send(200, {'revision': REVISION})
            return
        if self.path == '/sync/pull':
            if not self._auth():
                return
            with LOCK:
                if BUNDLE is None:
                    log('PULL  %s  dev=%s  данных нет' % (
                        self.client_ip(), short_dev(self.dev_id())))
                    self._send(404, {'error': 'no data'})
                    return
                log('PULL  %s  dev=%s  rev=%d  записей=%d' % (
                    self.client_ip(), short_dev(self.dev_id()),
                    REVISION, count_rows(BUNDLE)))
                self._send(200, BUNDLE)
            return
        self._send(404, {'error': 'not found'})

    def do_POST(self):
        global BUNDLE, REVISION
        if self.path != '/sync/push':
            self._send(404, {'error': 'not found'})
            return
        if not self._auth():
            return
        length = int(self.headers.get('Content-Length', '0'))
        raw = self.rfile.read(length)
        try:
            incoming = json.loads(raw.decode('utf-8'))
        except (json.JSONDecodeError, UnicodeDecodeError):
            self._send(400, {'error': 'bad json'})
            return
        if not isinstance(incoming, dict) or incoming.get('format') != 1:
            self._send(400, {'error': 'bad format'})
            return
        dev = short_dev(incoming.get('deviceId') or self.dev_id())
        with LOCK:
            stored = BUNDLE or {'format': 1}
            merged, added, updated = merge_bundles(stored, incoming)

            # Отдельно отслеживаем изменение общих настроек,
            # чтобы поднять ревизию даже без изменений в таблицах.
            shared_changed = (
                'shared_meta' in incoming
                and stored.get('shared_meta') != incoming.get('shared_meta')
            )

            if added or updated or shared_changed:
                REVISION += 1
                merged['serverSavedAt'] = datetime.now().isoformat(timespec='seconds')
                BUNDLE = merged
                save_state()
                parts = []
                if added:
                    parts.append('+%d' % added)
                if updated:
                    parts.append('~%d' % updated)
                if shared_changed:
                    parts.append('общие настройки')
                log('PUSH  %s  dev=%s  %s  rev=%d' % (
                    self.client_ip(), dev, ' '.join(parts), REVISION))
            else:
                log('PUSH  %s  dev=%s  без изменений  rev=%d' % (
                    self.client_ip(), dev, REVISION))
            self._send(200, {'ok': True, 'added': added,
                             'updated': updated, 'revision': REVISION})

    def log_message(self, fmt, *args):
        pass  # стандартный access-лог отключён, пишем свой


def main():
    global CONFIG
    p = argparse.ArgumentParser(description='Aquarium Journal sync server')
    p.add_argument('--host', default='0.0.0.0')
    p.add_argument('--port', type=int, default=8765)
    p.add_argument('--token', required=True)
    p.add_argument('--data', default='aquarium_sync.json')
    p.add_argument('--verbose', action='store_true',
                   help='логировать опросы версии (каждые 5 сек с устройства)')
    CONFIG = p.parse_args()
    load_state()
    rows = count_rows(BUNDLE) if BUNDLE else 0
    log('СТАРТ  порт=%d  данные=%s  rev=%d  записей=%d' % (
        CONFIG.port, CONFIG.data, REVISION, rows))
    server = ThreadingHTTPServer((CONFIG.host, CONFIG.port), Handler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        log('ОСТАНОВ')


if __name__ == '__main__':
    main()