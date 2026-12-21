allprojects {
    repositories {
        google()
        mavenCentral()
        // RuStore Push SDK (ru.rustore.sdk:pushclient).
        maven(url = "https://nexus-external.rustore.ru/repository/maven-rustore-exposed/")
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}
subprojects {
    project.evaluationDependsOn(":app")
}
subprojects {
    // AGP 9.3.1 падает на lint-анализе части плагинов (например, image_picker_android:
    // NoSuchMethodError в CommentDetector). Release-сборке lint не нужен.
    tasks.configureEach {
        if (name.startsWith("lintVital") || name == "lint") enabled = false
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
