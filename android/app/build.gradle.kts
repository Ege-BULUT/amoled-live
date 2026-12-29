plugins {
    id("com.android.application")
}

// Debug builds can read a local gallery: ./gradlew assembleDebug -Pgallery=http://10.0.2.2:8123
val home = "https://ege-bulut.github.io/amoled-live"
// The desktop player and the Android app share one version number. Read through a provider,
// so that Gradle's configuration cache notices a new one.
val cargo = providers.fileContents(layout.projectDirectory.file("../../player/Cargo.toml")).asText
val version = Regex("""(?m)^version = "(.+)"""").find(cargo.get())!!.groupValues[1]
val keystore: String? = System.getenv("AMOLED_ANDROID_KEYSTORE")
val testGallery = providers.gradleProperty("gallery").getOrElse(home)
val releases = "https://github.com/Ege-BULUT/amoled-live/releases/latest/download"

android {
    namespace = "com.egebulut.amoledlive"
    compileSdk = 36
    defaultConfig {
        applicationId = "com.egebulut.amoledlive"
        minSdk = 26
        targetSdk = 36
        versionName = version
        versionCode = version.substringBefore('-').split('.').fold(0) { code, part -> code * 100 + part.toInt() }
    }
    signingConfigs {
        if (keystore != null) create("release") {
            storeFile = file(keystore)
            storePassword = System.getenv("AMOLED_ANDROID_PASSWORD")
            keyAlias = "amoled"
            keyPassword = storePassword
        }
    }
    buildTypes {
        debug {
            buildConfigField("String", "GALLERY", "\"$testGallery\"")
            buildConfigField("String", "RELEASES", "\"${providers.gradleProperty("releases").getOrElse(releases)}\"")
        }
        release {
            buildConfigField("String", "GALLERY", "\"$home\"")
            buildConfigField("String", "RELEASES", "\"$releases\"")
            signingConfig = signingConfigs.findByName("release")
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"))
        }
    }
    buildFeatures { buildConfig = true }
    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
}

dependencies {
    // Ed25519 is in the platform only from Android 13. Tink covers the rest, and R8 keeps just that part.
    implementation("com.google.crypto.tink:tink-android:1.24.0")
    testImplementation("junit:junit:4.13.2")
    // The org.json of the test class path is an empty stub.
    testImplementation("org.json:json:20261213")
}

/** The gallery page and the public key have one home each, outside this folder. */
abstract class SiteAssets : DefaultTask() {
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val site: DirectoryProperty

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NAME_ONLY)
    abstract val key: RegularFileProperty

    /** A signed gallery to ship inside the app: ./gradlew assembleRelease -Pbundle=../dist */
    @get:Optional
    @get:InputDirectory
    @get:PathSensitive(PathSensitivity.RELATIVE)
    abstract val gallery: DirectoryProperty

    @get:OutputDirectory
    abstract val out: DirectoryProperty

    @get:Inject
    abstract val files: FileSystemOperations

    @TaskAction
    fun copy() {
        files.sync {
            from(site)
            from(key)
            into(out)
            if (gallery.isPresent) from(gallery) { into("gallery") }
        }
    }
}

val siteAssets = tasks.register<SiteAssets>("siteAssets") {
    site = rootDir.resolve("../site")
    key = rootDir.resolve("../player/runtime/trusted.pub")
    providers.gradleProperty("bundle").orNull?.let { gallery = rootDir.resolve(it) }
}
androidComponents.onVariants { it.sources.assets?.addGeneratedSourceDirectory(siteAssets, SiteAssets::out) }
