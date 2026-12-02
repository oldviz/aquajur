allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.layout.buildDirectory.value(
    layout.buildDirectory.dir("../../build").get()
)

subprojects {
    val newSubprojectBuildDir = rootProject.layout.buildDirectory.dir(project.name).get()
    project.layout.buildDirectory.value(newSubprojectBuildDir)
    
    // Оценка зависимостей от :app важна для некоторых плагинов Flutter
    evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}