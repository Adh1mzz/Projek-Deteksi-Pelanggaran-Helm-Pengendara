package id.motocheck.mobile

import android.Manifest
import android.annotation.SuppressLint
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Geocoder
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val oauthChannelName = "id.motocheck.mobile/oauth"
    private val locationChannelName = "id.motocheck.mobile/location"
    private val galleryChannelName = "id.motocheck.mobile/gallery"

    private var oauthChannel: MethodChannel? = null
    private var pendingOAuthDeepLink: String? = null
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureOAuthDeepLink(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureOAuthDeepLink(intent)
    }

    private fun captureOAuthDeepLink(intent: Intent?) {
        val data = intent?.data ?: return
        if (data.scheme.equals("motocheck", ignoreCase = true) &&
            data.host.equals("auth", ignoreCase = true)
        ) {
            val uriStr = data.toString()
            pendingOAuthDeepLink = uriStr
            mainHandler.post {
                oauthChannel?.invokeMethod("onOAuthDeepLink", uriStr)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val oChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, oauthChannelName)
        oauthChannel = oChannel
        oChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getSigningSha1" -> result.success(readSigningSha1())
                "getPendingOAuthDeepLink" -> {
                    val link = pendingOAuthDeepLink
                    pendingOAuthDeepLink = null
                    result.success(link)
                }
                "openExternalUrl" -> {
                    val rawUrl = call.argument<String>("url")?.trim().orEmpty()
                    result.success(openExternalUrl(rawUrl))
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, locationChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCurrentLocation" -> fetchCurrentLocation(result)
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, galleryChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveImageToGallery" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        val filename = call.argument<String>("filename")?.trim().orEmpty()
                        val mimeType = call.argument<String>("mimeType")?.trim().orEmpty()
                            .ifEmpty { "image/png" }
                        if (bytes == null || bytes.isEmpty() || filename.isEmpty()) {
                            result.error("INVALID_ARGS", "Data gambar atau nama file tidak valid.", null)
                        } else {
                            saveImageToGallery(bytes, filename, mimeType, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun saveImageToGallery(
        bytes: ByteArray,
        filename: String,
        mimeType: String,
        result: MethodChannel.Result
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val hasWrite = ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.WRITE_EXTERNAL_STORAGE
            ) == PackageManager.PERMISSION_GRANTED
            if (!hasWrite) {
                result.error("PERMISSION_DENIED", "Izin penyimpanan galeri belum diberikan.", null)
                return
            }
        }

        ioExecutor.execute {
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val resolver = applicationContext.contentResolver
                    val values = ContentValues().apply {
                        put(MediaStore.Images.Media.DISPLAY_NAME, filename)
                        put(MediaStore.Images.Media.MIME_TYPE, mimeType)
                        put(
                            MediaStore.Images.Media.RELATIVE_PATH,
                            "${Environment.DIRECTORY_PICTURES}/MotoCheck"
                        )
                        put(MediaStore.Images.Media.IS_PENDING, 1)
                    }
                    val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
                        ?: throw IllegalStateException("Gagal membuat entri MediaStore.")
                    try {
                        resolver.openOutputStream(uri)?.use { out ->
                            out.write(bytes)
                            out.flush()
                        } ?: throw IllegalStateException("Gagal membuka stream tulis galeri.")
                        values.clear()
                        values.put(MediaStore.Images.Media.IS_PENDING, 0)
                        resolver.update(uri, values, null, null)
                        mainHandler.post { result.success(uri.toString()) }
                    } catch (writeErr: Exception) {
                        try {
                            resolver.delete(uri, null, null)
                        } catch (_: Exception) {
                        }
                        throw writeErr
                    }
                } else {
                    @Suppress("DEPRECATION")
                    val picturesDir = Environment.getExternalStoragePublicDirectory(
                        Environment.DIRECTORY_PICTURES
                    )
                    val targetDir = File(picturesDir, "MotoCheck")
                    if (!targetDir.exists()) {
                        targetDir.mkdirs()
                    }
                    val outFile = File(targetDir, filename)
                    FileOutputStream(outFile).use { out ->
                        out.write(bytes)
                        out.flush()
                    }
                    MediaScannerConnection.scanFile(
                        applicationContext,
                        arrayOf(outFile.absolutePath),
                        arrayOf(mimeType),
                        null
                    )
                    mainHandler.post { result.success(outFile.absolutePath) }
                }
            } catch (e: Exception) {
                mainHandler.post {
                    result.error(
                        "SAVE_FAILED",
                        e.message ?: "Gagal menyimpan gambar ke galeri.",
                        null
                    )
                }
            }
        }
    }

    private fun hasLocationPermission(): Boolean {
        val fine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val coarse = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        return fine || coarse
    }

    @SuppressLint("MissingPermission")
    private fun fetchCurrentLocation(result: MethodChannel.Result) {
        if (!hasLocationPermission()) {
            result.error("PERMISSION_DENIED", "Izin lokasi belum diberikan.", null)
            return
        }

        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        if (lm == null) {
            result.error("NO_LOCATION_MANAGER", "Layanan lokasi tidak tersedia.", null)
            return
        }

        val providers = buildList {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                lm.isProviderEnabled(LocationManager.FUSED_PROVIDER)
            ) {
                add(LocationManager.FUSED_PROVIDER)
            }
            if (lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                add(LocationManager.GPS_PROVIDER)
            }
            if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                add(LocationManager.NETWORK_PROVIDER)
            }
        }

        // Cari lastKnownLocation yang paling baru (<= 10 menit)
        var bestLast: Location? = null
        val checkProviders = if (providers.isNotEmpty()) {
            providers
        } else {
            listOf(LocationManager.GPS_PROVIDER, LocationManager.NETWORK_PROVIDER)
        }
        for (p in checkProviders) {
            try {
                val loc = lm.getLastKnownLocation(p) ?: continue
                if (bestLast == null || loc.time > bestLast!!.time) {
                    bestLast = loc
                }
            } catch (_: Exception) {
            }
        }

        val now = System.currentTimeMillis()
        if (bestLast != null && (now - bestLast!!.time) <= 10 * 60 * 1000L) {
            respondWithLocation(bestLast!!, result)
            return
        }

        if (providers.isEmpty()) {
            if (bestLast != null) {
                respondWithLocation(bestLast!!, result)
            } else {
                result.error("GPS_DISABLED", "GPS atau layanan lokasi perangkat belum aktif.", null)
            }
            return
        }

        var completed = false
        var activeListener: LocationListener? = null
        val timeoutRunnable = Runnable {
            if (completed) return@Runnable
            completed = true
            try {
                activeListener?.let { lm.removeUpdates(it) }
            } catch (_: Exception) {
            }
            if (bestLast != null) {
                respondWithLocation(bestLast!!, result)
            } else {
                result.error("TIMEOUT", "Gagal mendapatkan titik GPS tepat waktu.", null)
            }
        }

        activeListener = object : LocationListener {
            override fun onLocationChanged(location: Location) {
                if (completed) return
                completed = true
                mainHandler.removeCallbacks(timeoutRunnable)
                try {
                    lm.removeUpdates(this)
                } catch (_: Exception) {
                }
                respondWithLocation(location, result)
            }

            @Deprecated("Deprecated in Android API")
            override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
            override fun onProviderEnabled(provider: String) {}
            override fun onProviderDisabled(provider: String) {}
        }

        try {
            for (p in providers) {
                lm.requestLocationUpdates(p, 0L, 0f, activeListener, Looper.getMainLooper())
            }
            mainHandler.postDelayed(timeoutRunnable, 8000L)
        } catch (e: Exception) {
            if (!completed) {
                completed = true
                if (bestLast != null) {
                    respondWithLocation(bestLast!!, result)
                } else {
                    result.error("LOCATION_ERROR", e.message ?: "Gagal membaca lokasi.", null)
                }
            }
        }
    }

    private fun respondWithLocation(location: Location, result: MethodChannel.Result) {
        val lat = location.latitude
        val lon = location.longitude
        ioExecutor.execute {
            var city = ""
            try {
                if (Geocoder.isPresent()) {
                    val geocoder = Geocoder(this, Locale("id", "ID"))
                    @Suppress("DEPRECATION")
                    val list = geocoder.getFromLocation(lat, lon, 1)
                    if (!list.isNullOrEmpty()) {
                        val addr = list[0]
                        city = (addr.subAdminArea
                            ?: addr.locality
                            ?: addr.subLocality
                            ?: addr.adminArea
                            ?: "").trim()
                        city = city
                            .replace(Regex("^Kota\\s+", RegexOption.IGNORE_CASE), "")
                            .replace(Regex("^Kabupaten\\s+", RegexOption.IGNORE_CASE), "")
                            .replace(Regex("^Kab\\.\\s*", RegexOption.IGNORE_CASE), "")
                            .trim()
                    }
                }
            } catch (_: Exception) {
            }
            mainHandler.post {
                result.success(
                    mapOf(
                        "lat" to lat,
                        "lon" to lon,
                        "city" to city
                    )
                )
            }
        }
    }

    private fun openExternalUrl(rawUrl: String): Boolean {
        if (!rawUrl.startsWith("https://") && !rawUrl.startsWith("http://")) {
            return false
        }
        return try {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(rawUrl)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun readSigningSha1(): String {
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES
                )
                val signingInfo = info.signingInfo
                if (signingInfo == null) emptyArray()
                else if (signingInfo.hasMultipleSigners()) signingInfo.apkContentsSigners
                else signingInfo.signingCertificateHistory
            } else {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNATURES
                )
                info.signatures ?: emptyArray()
            }
            if (signatures.isEmpty()) return ""
            val md = MessageDigest.getInstance("SHA1")
            val digest = md.digest(signatures[0].toByteArray())
            digest.joinToString(":") { b -> "%02X".format(b) }
        } catch (_: Exception) {
            ""
        }
    }
}
