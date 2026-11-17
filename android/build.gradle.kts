allprojects {
    repositories {
        google()
        mavenCentral()
    }
    // A plugin asks for androidx.lifecycle "latest", and 2.11.0 needs
    // compileSdk 37 + Android Gradle plugin 9.1, which this project (36 /
    // 8.11) does not have yet. Hold every lifecycle artifact on 2.10.0 - all
    // of them together, so the family never mixes versions.
    configurations.all {
        resolutionStrategy.eachDependency {
            // Unconditional: the plugin asks for a range/"+", not "2.11.0",
            // so a check on the requested version never matched.
            if (requested.group == "androidx.lifecycle") {
                useVersion("2.10.0")
                because("2.11 needs compileSdk 37 and AGP 9.1")
            }
        }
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

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
