package com.deltalocalforce.delta_local_force

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothServerSocket
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.BufferedWriter
import java.io.File
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.Inet4Address
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "delta_local_force/native"
        private const val BT_EVENT_CHANNEL = "delta_local_force/bt_events"
        private const val SERVICE_NAME = "DeltaLocalForce"
        private val SERVICE_UUID: UUID = UUID.fromString("d1f00001-7e4a-4b8e-9c2a-5f8d0e1a2b3c")
        private const val REQ_PERMISSIONS = 45401
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val ioExecutor = Executors.newCachedThreadPool()

    private var multicastLock: WifiManager.MulticastLock? = null
    private var btEventSink: EventChannel.EventSink? = null

    // Bluetooth Classic RFCOMM Server state (Host)
    private var serverSocket: BluetoothServerSocket? = null
    private val serverRunning = AtomicBoolean(false)
    private val connCounter = AtomicInteger(1)
    private val serverClients = ConcurrentHashMap<String, BtConn>()

    // Bluetooth Classic RFCOMM Client state (Guest)
    private var clientConn: BtConn? = null

    // Bluetooth device discovery receiver
    private var discoveryRegistered = false
    private val discoveryReceiver = object : BroadcastReceiver() {
        @SuppressLint("MissingPermission")
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == BluetoothDevice.ACTION_FOUND) {
                val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                }
                if (device != null) {
                    val name = try { device.name } catch (_: Exception) { null }
                    val address = device.address ?: return
                    val bonded = try { device.bondState == BluetoothDevice.BOND_BONDED } catch (_: Exception) { false }
                    emitBtEvent(mapOf(
                        "event" to "device_found",
                        "name" to (name ?: address),
                        "address" to address,
                        "bonded" to bonded
                    ))
                }
            }
        }
    }

    private data class BtConn(
        val id: String,
        val socket: BluetoothSocket,
        val writer: BufferedWriter
    ) {
        @Synchronized
        fun sendLine(line: String) {
            writer.write(line)
            writer.newLine()
            writer.flush()
        }

        fun closeQuietly() {
            try { writer.close() } catch (_: Exception) {}
            try { socket.close() } catch (_: Exception) {}
        }
    }

    private fun getBtAdapter(): BluetoothAdapter? {
        val mgr = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return mgr?.adapter
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, BT_EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    btEventSink = events
                }
                override fun onCancel(arguments: Any?) {
                    btEventSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestBluetoothPermissions" -> {
                        requestBluetoothPermissions()
                        result.success(hasBluetoothPermissions())
                    }
                    "hasBluetoothPermissions" -> {
                        result.success(hasBluetoothPermissions())
                    }
                    "prepareLocalNetwork" -> {
                        val bindWifi = call.argument<Boolean>("bindWifi") ?: false
                        val info = prepareLocalNetwork(bindWifi)
                        result.success(info)
                    }
                    "releaseLocalNetwork" -> {
                        releaseLocalNetwork()
                        result.success(true)
                    }
                    "getWifiNetworkInfo" -> {
                        result.success(getWifiNetworkInfo())
                    }
                    "getInstalledApkPath" -> {
                        result.success(applicationInfo.sourceDir)
                    }
                    "shareAppApk" -> {
                        val ok = shareInstalledApk()
                        result.success(ok)
                    }
                    "btIsEnabled" -> {
                        val adapter = getBtAdapter()
                        result.success(adapter != null && adapter.isEnabled)
                    }
                    "btMakeDiscoverable" -> {
                        makeBtDiscoverable()
                        result.success(true)
                    }
                    "btStartServer" -> {
                        val ok = startBtServer()
                        result.success(ok)
                    }
                    "btStopServer" -> {
                        stopBtServer()
                        result.success(true)
                    }
                    "btSendToClient" -> {
                        val connId = call.argument<String>("connId") ?: ""
                        val data = call.argument<String>("data") ?: ""
                        sendToBtClient(connId, data)
                        result.success(true)
                    }
                    "btDisconnectClient" -> {
                        val connId = call.argument<String>("connId") ?: ""
                        serverClients.remove(connId)?.closeQuietly()
                        result.success(true)
                    }
                    "btGetPairedDevices" -> {
                        result.success(getPairedDevices())
                    }
                    "btStartDiscovery" -> {
                        result.success(startBtDiscovery())
                    }
                    "btStopDiscovery" -> {
                        stopBtDiscovery()
                        result.success(true)
                    }
                    "btConnect" -> {
                        val address = call.argument<String>("address") ?: ""
                        connectBtClient(address, result)
                    }
                    "btClientSend" -> {
                        val data = call.argument<String>("data") ?: ""
                        sendBtClientData(data)
                        result.success(true)
                    }
                    "btClientDisconnect" -> {
                        disconnectBtClient()
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun emitBtEvent(map: Map<String, Any?>) {
        mainHandler.post {
            try {
                btEventSink?.success(map)
            } catch (_: Exception) {}
        }
    }

    // -------------------------------------------------------------------------
    // Wi-Fi Network Binding (fixes Android 10-15 offline Hotspot routing!)
    // & MulticastLock (fixes Android Wi-Fi dropping UDP broadcasts!)
    // -------------------------------------------------------------------------
    private fun prepareLocalNetwork(bindWifi: Boolean): Map<String, Any?> {
        try {
            val wifiMgr = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            if (wifiMgr != null && (multicastLock == null || multicastLock?.isHeld == false)) {
                multicastLock = wifiMgr.createMulticastLock("DeltaLocalForceMulticast").apply {
                    setReferenceCounted(false)
                    acquire()
                }
            }
        } catch (_: Exception) {}

        var boundToWifi = false
        if (bindWifi) {
            try {
                val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
                val wifiNet = findWifiNetwork(cm)
                if (cm != null && wifiNet != null) {
                    boundToWifi = cm.bindProcessToNetwork(wifiNet)
                }
            } catch (_: Exception) {}
        }

        val info = getWifiNetworkInfo().toMutableMap()
        info["boundToWifi"] = boundToWifi
        info["multicastLocked"] = multicastLock?.isHeld == true
        return info
    }

    private fun releaseLocalNetwork() {
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            cm?.bindProcessToNetwork(null)
        } catch (_: Exception) {}
        try {
            if (multicastLock?.isHeld == true) {
                multicastLock?.release()
            }
        } catch (_: Exception) {}
        multicastLock = null
    }

    private fun findWifiNetwork(cm: ConnectivityManager?): Network? {
        if (cm == null) return null
        @Suppress("DEPRECATION")
        val networks = cm.allNetworks
        for (net in networks) {
            val caps = cm.getNetworkCapabilities(net) ?: continue
            if (caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)) {
                return net
            }
        }
        return null
    }

    private fun getWifiNetworkInfo(): Map<String, Any?> {
        var wifiIp: String? = null
        var gatewayIp: String? = null
        try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager
            val wifiNet = findWifiNetwork(cm)
            if (cm != null && wifiNet != null) {
                val lp = cm.getLinkProperties(wifiNet)
                if (lp != null) {
                    for (la in lp.linkAddresses) {
                        val addr = la.address
                        if (addr is Inet4Address && !addr.isLoopbackAddress) {
                            wifiIp = addr.hostAddress
                            break
                        }
                    }
                    for (route in lp.routes) {
                        val gw = route.gateway
                        if (gw is Inet4Address && !gw.isAnyLocalAddress && !gw.isLoopbackAddress) {
                            gatewayIp = gw.hostAddress
                            break
                        }
                    }
                }
            }
        } catch (_: Exception) {}

        return mapOf(
            "wifiIp" to wifiIp,
            "gatewayIp" to gatewayIp
        )
    }

    // -------------------------------------------------------------------------
    // Offline APK Sharing via Bluetooth / Quick Share / Nearby Share
    // -------------------------------------------------------------------------
    private fun shareInstalledApk(): Boolean {
        return try {
            val srcApk = File(applicationInfo.sourceDir)
            val shareDir = File(cacheDir, "share").apply { mkdirs() }
            val dstApk = File(shareDir, "DeltaNAWAF.apk")
            srcApk.copyTo(dstApk, overwrite = true)

            val uri = FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                dstApk
            )
            val intent = Intent(Intent.ACTION_SEND).apply {
                // Using */* ensures Android Bluetooth Share always appears in the chooser!
                type = "*/*"
                putExtra(Intent.EXTRA_STREAM, uri)
                putExtra(Intent.EXTRA_SUBJECT, "Delta NAWAF APK")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            val chooser = Intent.createChooser(intent, "Share Delta NAWAF (APK)")
            startActivity(chooser)
            true
        } catch (_: Exception) {
            false
        }
    }

    // -------------------------------------------------------------------------
    // Native Android Bluetooth Classic RFCOMM Multiplayer (works WITHOUT Wi-Fi!)
    // -------------------------------------------------------------------------
    private fun hasBluetoothPermissions(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.BLUETOOTH_SCAN) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun requestBluetoothPermissions() {
        val perms = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            arrayOf(
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_ADVERTISE
            )
        } else {
            arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        ActivityCompat.requestPermissions(this, perms, REQ_PERMISSIONS)
    }

    @SuppressLint("MissingPermission")
    private fun makeBtDiscoverable() {
        try {
            if (!hasBluetoothPermissions()) {
                requestBluetoothPermissions()
                return
            }
            val intent = Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE).apply {
                putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 180)
            }
            startActivity(intent)
        } catch (_: Exception) {}
    }

    @SuppressLint("MissingPermission")
    private fun startBtServer(): Boolean {
        stopBtServer()
        if (!hasBluetoothPermissions()) return false
        val adapter = getBtAdapter() ?: return false
        if (!adapter.isEnabled) return false

        return try {
            val ss = adapter.listenUsingInsecureRfcommWithServiceRecord(SERVICE_NAME, SERVICE_UUID)
            serverSocket = ss
            serverRunning.set(true)

            ioExecutor.execute {
                while (serverRunning.get()) {
                    val socket = try {
                        ss.accept()
                    } catch (_: Exception) {
                        break
                    } ?: continue

                    val connId = "bt_${connCounter.getAndIncrement()}"
                    val writer = BufferedWriter(OutputStreamWriter(socket.outputStream, Charsets.UTF_8))
                    val conn = BtConn(connId, socket, writer)
                    serverClients[connId] = conn

                    val devName = try { socket.remoteDevice?.name ?: "Android BT" } catch (_: Exception) { "Android BT" }
                    emitBtEvent(mapOf(
                        "event" to "client_connected",
                        "connId" to connId,
                        "name" to devName
                    ))

                    ioExecutor.execute {
                        try {
                            val reader = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8))
                            while (serverRunning.get()) {
                                val line = reader.readLine() ?: break
                                emitBtEvent(mapOf(
                                    "event" to "client_message",
                                    "connId" to connId,
                                    "data" to line
                                ))
                            }
                        } catch (_: Exception) {
                        } finally {
                            serverClients.remove(connId)?.closeQuietly()
                            emitBtEvent(mapOf(
                                "event" to "client_disconnected",
                                "connId" to connId
                            ))
                        }
                    }
                }
            }
            true
        } catch (_: Exception) {
            stopBtServer()
            false
        }
    }

    private fun stopBtServer() {
        serverRunning.set(false)
        val ss = serverSocket
        serverSocket = null
        val clients = serverClients.values.toList()
        serverClients.clear()
        ioExecutor.execute {
            try { ss?.close() } catch (_: Exception) {}
            for (conn in clients) {
                conn.closeQuietly()
            }
        }
    }

    private fun sendToBtClient(connId: String, data: String) {
        val conn = serverClients[connId] ?: return
        ioExecutor.execute {
            try {
                conn.sendLine(data)
            } catch (_: Exception) {
                serverClients.remove(connId)?.closeQuietly()
                emitBtEvent(mapOf("event" to "client_disconnected", "connId" to connId))
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun getPairedDevices(): List<Map<String, Any?>> {
        if (!hasBluetoothPermissions()) return emptyList()
        val adapter = getBtAdapter() ?: return emptyList()
        if (!adapter.isEnabled) return emptyList()
        return try {
            adapter.bondedDevices?.map { dev ->
                mapOf(
                    "name" to (dev.name ?: dev.address),
                    "address" to dev.address,
                    "bonded" to true
                )
            } ?: emptyList()
        } catch (_: Exception) {
            emptyList()
        }
    }

    @SuppressLint("MissingPermission")
    private fun startBtDiscovery(): Boolean {
        if (!hasBluetoothPermissions()) {
            requestBluetoothPermissions()
            return false
        }
        val adapter = getBtAdapter() ?: return false
        if (!adapter.isEnabled) return false

        return try {
            if (!discoveryRegistered) {
                val filter = IntentFilter(BluetoothDevice.ACTION_FOUND)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    registerReceiver(discoveryReceiver, filter, Context.RECEIVER_EXPORTED)
                } else {
                    registerReceiver(discoveryReceiver, filter)
                }
                discoveryRegistered = true
            }
            if (adapter.isDiscovering) adapter.cancelDiscovery()
            adapter.startDiscovery()
        } catch (_: Exception) {
            false
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopBtDiscovery() {
        try {
            getBtAdapter()?.cancelDiscovery()
        } catch (_: Exception) {}
        if (discoveryRegistered) {
            try { unregisterReceiver(discoveryReceiver) } catch (_: Exception) {}
            discoveryRegistered = false
        }
    }

    @SuppressLint("MissingPermission")
    private fun connectBtClient(address: String, result: MethodChannel.Result) {
        disconnectBtClient()
        if (!hasBluetoothPermissions()) {
            result.success(false)
            return
        }
        val adapter = getBtAdapter()
        if (adapter == null || !adapter.isEnabled || address.isBlank()) {
            result.success(false)
            return
        }

        ioExecutor.execute {
            try {
                if (adapter.isDiscovering) adapter.cancelDiscovery()
                val device = adapter.getRemoteDevice(address)
                val socket = device.createInsecureRfcommSocketToServiceRecord(SERVICE_UUID)
                socket.connect()

                val writer = BufferedWriter(OutputStreamWriter(socket.outputStream, Charsets.UTF_8))
                val conn = BtConn("client", socket, writer)
                clientConn = conn

                mainHandler.post { result.success(true) }
                emitBtEvent(mapOf("event" to "connected"))

                val reader = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8))
                while (clientConn === conn) {
                    val line = reader.readLine() ?: break
                    emitBtEvent(mapOf("event" to "message", "data" to line))
                }
            } catch (_: Exception) {
                mainHandler.post {
                    try { result.success(false) } catch (_: Exception) {}
                }
            } finally {
                val hadConn = clientConn != null
                disconnectBtClient()
                if (hadConn) {
                    emitBtEvent(mapOf("event" to "disconnected"))
                }
            }
        }
    }

    private fun sendBtClientData(data: String) {
        val conn = clientConn ?: return
        ioExecutor.execute {
            try {
                conn.sendLine(data)
            } catch (_: Exception) {
                disconnectBtClient()
                emitBtEvent(mapOf("event" to "disconnected"))
            }
        }
    }

    private fun disconnectBtClient() {
        val conn = clientConn
        clientConn = null
        if (conn != null) {
            ioExecutor.execute { conn.closeQuietly() }
        }
    }

    override fun onDestroy() {
        stopBtDiscovery()
        stopBtServer()
        disconnectBtClient()
        releaseLocalNetwork()
        super.onDestroy()
    }
}
