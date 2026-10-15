allprojects {
    repositories {
        google()
        mavenCentral()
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

// Workaround para `camera_android_camerax` (androidx.camera): `camera-core`
// expone una anotación jspecify `@NonNull` sobre un miembro tipado
// `androidx.concurrent.futures.CallbackToFutureAdapter`, pero declara
// `androidx.concurrent:concurrent-futures` **solo** como dependencia de runtime.
// Por eso esa clase no llega al classpath de compilación de los consumidores y
// javac falla al procesar la anotación:
//   "class file for androidx.concurrent.futures.CallbackToFutureAdapter not found"
// Se añade explícitamente a los módulos Android para que puedan compilar.
// (Issue: issuetracker.google.com/issues/543937345)
subprojects {
    plugins.withId("com.android.library") {
        dependencies.add(
            "implementation",
            "androidx.concurrent:concurrent-futures:1.2.0",
        )
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
