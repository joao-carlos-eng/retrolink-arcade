package com.retrolink.arcade

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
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
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedReader
import java.io.IOException
import java.io.InputStreamReader
import java.util.UUID
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class BluetoothTransportPlugin(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val METHOD_CHANNEL = "com.retrolink.arcade/bluetooth"
        private const val EVENT_CHANNEL = "com.retrolink.arcade/bluetooth_events"
        private const val SERVICE_NAME = "RetroLinkArcade"
        private val SERVICE_UUID: UUID = UUID.fromString("7a4b9e20-5c11-4d3e-9f88-2b6c1d4a8e01")
        private const val REQUEST_PERMISSIONS_CODE = 45451
    }

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    private var serverSocket: BluetoothServerSocket? = null
    private var connectedSocket: BluetoothSocket? = null
    private var discoveryReceiver: BroadcastReceiver? = null
    private val isDisposed = AtomicBoolean(false)

    private val ioExecutor: ExecutorService = Executors.newCachedThreadPool()
    private val writeExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    private val bluetoothAdapter: BluetoothAdapter?
        get() = (activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        if (isDisposed.get()) return
        mainHandler.post {
            if (!isDisposed.get()) {
                eventSink?.success(payload)
            }
        }
    }

    private fun emitState(state: String, peerName: String? = null, peerId: String? = null) {
        val map = mutableMapOf<String, Any?>(
            "event" to "state",
            "state" to state
        )
        if (peerName != null) map["peerName"] = peerName
        if (peerId != null) map["peerId"] = peerId
        emitEvent(map)
    }

    private fun emitError(message: String) {
        emitEvent(mapOf("event" to "error", "message" to message))
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(bluetoothAdapter != null)
            "isEnabled" -> result.success(bluetoothAdapter?.isEnabled == true)
            "requestPermissions" -> handleRequestPermissions(result)
            "requestDiscoverable" -> handleRequestDiscoverable(result)
            "getBondedDevices" -> handleGetBondedDevices(result)
            "startHosting" -> handleStartHosting(result)
            "startDiscovery" -> handleStartDiscovery(result)
            "stopDiscovery" -> {
                stopDiscoveryInternal()
                result.success(true)
            }
            "connect" -> {
                val deviceId = call.argument<String>("deviceId")
                if (deviceId.isNullOrBlank()) {
                    result.error("INVALID_ARGS", "deviceId é obrigatório", null)
                } else {
                    handleConnect(deviceId, result)
                }
            }
            "send" -> {
                val data = call.argument<String>("data")
                if (data == null) {
                    result.error("INVALID_ARGS", "data é obrigatório", null)
                } else {
                    handleSend(data, result)
                }
            }
            "disconnect" -> {
                disconnectInternal(emitDisconnected = true)
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private fun requiredPermissions(): List<String> {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            listOf(
                Manifest.permission.BLUETOOTH_SCAN,
                Manifest.permission.BLUETOOTH_CONNECT,
                Manifest.permission.BLUETOOTH_ADVERTISE
            )
        } else {
            listOf(Manifest.permission.ACCESS_FINE_LOCATION)
        }
    }

    private fun hasAllPermissions(): Boolean {
        return requiredPermissions().all { perm ->
            ContextCompat.checkSelfPermission(activity, perm) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun handleRequestPermissions(result: MethodChannel.Result) {
        val missing = requiredPermissions().filter { perm ->
            ContextCompat.checkSelfPermission(activity, perm) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(activity, missing.toTypedArray(), REQUEST_PERMISSIONS_CODE)
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != REQUEST_PERMISSIONS_CODE) return false
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        val pending = pendingPermissionResult
        pendingPermissionResult = null
        mainHandler.post {
            pending?.success(granted)
        }
        return true
    }

    @SuppressLint("MissingPermission")
    private fun handleRequestDiscoverable(result: MethodChannel.Result) {
        if (!hasAllPermissions()) {
            result.error("PERMISSION_DENIED", "Permissões Bluetooth não concedidas.", null)
            return
        }
        try {
            val intent = Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE).apply {
                putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 300)
            }
            activity.startActivity(intent)
            result.success(true)
        } catch (e: SecurityException) {
            result.error("SECURITY_ERROR", e.message, null)
        } catch (e: Exception) {
            result.error("DISCOVERABLE_ERROR", e.message, null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleGetBondedDevices(result: MethodChannel.Result) {
        val adapter = bluetoothAdapter
        if (adapter == null) {
            result.success(emptyList<Map<String, Any?>>())
            return
        }
        if (!hasAllPermissions()) {
            result.error("PERMISSION_DENIED", "Permissões Bluetooth não concedidas.", null)
            return
        }
        try {
            val devices = adapter.bondedDevices.orEmpty().map { device ->
                mapOf(
                    "id" to device.address,
                    "name" to (device.name ?: device.address),
                    "bonded" to true
                )
            }
            result.success(devices)
        } catch (e: SecurityException) {
            result.error("SECURITY_ERROR", e.message, null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleStartHosting(result: MethodChannel.Result) {
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BT_DISABLED", "Bluetooth indisponível ou desligado.", null)
            return
        }
        if (!hasAllPermissions()) {
            result.error("PERMISSION_DENIED", "Permissões Bluetooth não concedidas.", null)
            return
        }

        disconnectInternal(emitDisconnected = false)
        emitState("hosting")
        result.success(true)

        ioExecutor.execute {
            try {
                val ss = adapter.listenUsingRfcommWithServiceRecord(SERVICE_NAME, SERVICE_UUID)
                serverSocket = ss
                val socket = ss.accept()
                try {
                    ss.close()
                } catch (_: IOException) {
                }
                if (serverSocket === ss) {
                    serverSocket = null
                }
                connectedSocket = socket
                val peerName = try {
                    socket.remoteDevice?.name ?: socket.remoteDevice?.address ?: "Jogador 2"
                } catch (_: SecurityException) {
                    "Jogador 2"
                }
                val peerId = socket.remoteDevice?.address ?: "bt-peer"
                emitState("connected", peerName = peerName, peerId = peerId)
                startReadLoop(socket)
            } catch (e: SecurityException) {
                emitError("Permissão Bluetooth negada ao hospedar: ${e.message}")
                emitState("disconnected")
            } catch (e: IOException) {
                if (!isDisposed.get()) {
                    emitError("Servidor Bluetooth encerrado: ${e.message}")
                    emitState("disconnected")
                }
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleStartDiscovery(result: MethodChannel.Result) {
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BT_DISABLED", "Bluetooth indisponível ou desligado.", null)
            return
        }
        if (!hasAllPermissions()) {
            result.error("PERMISSION_DENIED", "Permissões Bluetooth não concedidas.", null)
            return
        }

        stopDiscoveryInternal()

        try {
            adapter.bondedDevices.orEmpty().forEach { device ->
                emitEvent(
                    mapOf(
                        "event" to "peer_found",
                        "id" to device.address,
                        "name" to (device.name ?: device.address),
                        "bonded" to true
                    )
                )
            }

            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context?, intent: Intent?) {
                    when (intent?.action) {
                        BluetoothDevice.ACTION_FOUND -> {
                            val device: BluetoothDevice? =
                                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                    intent.getParcelableExtra(
                                        BluetoothDevice.EXTRA_DEVICE,
                                        BluetoothDevice::class.java
                                    )
                                } else {
                                    @Suppress("DEPRECATION")
                                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                                }
                            if (device != null) {
                                val name = try {
                                    device.name ?: device.address
                                } catch (_: SecurityException) {
                                    device.address
                                }
                                val bonded = try {
                                    device.bondState == BluetoothDevice.BOND_BONDED
                                } catch (_: SecurityException) {
                                    false
                                }
                                emitEvent(
                                    mapOf(
                                        "event" to "peer_found",
                                        "id" to device.address,
                                        "name" to name,
                                        "bonded" to bonded
                                    )
                                )
                            }
                        }
                        BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                            emitEvent(mapOf("event" to "discovery_finished"))
                        }
                    }
                }
            }

            val filter = IntentFilter().apply {
                addAction(BluetoothDevice.ACTION_FOUND)
                addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                activity.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                activity.registerReceiver(receiver, filter)
            }
            discoveryReceiver = receiver

            if (adapter.isDiscovering) {
                adapter.cancelDiscovery()
            }
            val started = adapter.startDiscovery()
            result.success(started)
        } catch (e: SecurityException) {
            result.error("SECURITY_ERROR", e.message, null)
        } catch (e: Exception) {
            result.error("DISCOVERY_ERROR", e.message, null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopDiscoveryInternal() {
        try {
            val adapter = bluetoothAdapter
            if (adapter != null && hasAllPermissions() && adapter.isDiscovering) {
                adapter.cancelDiscovery()
            }
        } catch (_: SecurityException) {
        } catch (_: Exception) {
        }
        val receiver = discoveryReceiver
        discoveryReceiver = null
        if (receiver != null) {
            try {
                activity.unregisterReceiver(receiver)
            } catch (_: IllegalArgumentException) {
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleConnect(deviceId: String, result: MethodChannel.Result) {
        val adapter = bluetoothAdapter
        if (adapter == null || !adapter.isEnabled) {
            result.error("BT_DISABLED", "Bluetooth indisponível ou desligado.", null)
            return
        }
        if (!hasAllPermissions()) {
            result.error("PERMISSION_DENIED", "Permissões Bluetooth não concedidas.", null)
            return
        }

        stopDiscoveryInternal()
        disconnectInternal(emitDisconnected = false)
        emitState("connecting", peerId = deviceId)
        result.success(true)

        ioExecutor.execute {
            try {
                val device = adapter.getRemoteDevice(deviceId)
                val socket = device.createRfcommSocketToServiceRecord(SERVICE_UUID)
                socket.connect()
                connectedSocket = socket
                val peerName = try {
                    device.name ?: device.address
                } catch (_: SecurityException) {
                    device.address
                }
                emitState("connected", peerName = peerName, peerId = device.address)
                startReadLoop(socket)
            } catch (e: SecurityException) {
                emitError("Permissão Bluetooth negada ao conectar: ${e.message}")
                emitState("disconnected")
            } catch (e: IOException) {
                emitError("Falha ao conectar via Bluetooth: ${e.message}")
                emitState("disconnected")
            } catch (e: IllegalArgumentException) {
                emitError("Endereço Bluetooth inválido: $deviceId")
                emitState("disconnected")
            }
        }
    }

    private fun startReadLoop(socket: BluetoothSocket) {
        try {
            val reader = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8))
            while (connectedSocket === socket && !isDisposed.get()) {
                val line = reader.readLine() ?: break
                if (line.isNotEmpty()) {
                    emitEvent(mapOf("event" to "message", "data" to line))
                }
            }
        } catch (e: IOException) {
            if (connectedSocket === socket && !isDisposed.get()) {
                emitError("Conexão Bluetooth interrompida: ${e.message}")
            }
        } finally {
            if (connectedSocket === socket) {
                disconnectInternal(emitDisconnected = true)
            }
        }
    }

    private fun handleSend(data: String, result: MethodChannel.Result) {
        val socket = connectedSocket
        if (socket == null || !socket.isConnected) {
            result.error("NOT_CONNECTED", "Nenhum dispositivo Bluetooth conectado.", null)
            return
        }
        writeExecutor.execute {
            try {
                val bytes = (data + "\n").toByteArray(Charsets.UTF_8)
                val out = socket.outputStream
                out.write(bytes)
                out.flush()
                mainHandler.post { result.success(true) }
            } catch (e: IOException) {
                mainHandler.post { result.error("SEND_ERROR", e.message, null) }
                disconnectInternal(emitDisconnected = true)
            }
        }
    }

    private fun disconnectInternal(emitDisconnected: Boolean) {
        stopDiscoveryInternal()
        val ss = serverSocket
        serverSocket = null
        if (ss != null) {
            try {
                ss.close()
            } catch (_: IOException) {
            }
        }
        val cs = connectedSocket
        connectedSocket = null
        if (cs != null) {
            try {
                cs.close()
            } catch (_: IOException) {
            }
        }
        if (emitDisconnected) {
            emitState("disconnected")
        }
    }

    fun dispose() {
        isDisposed.set(true)
        disconnectInternal(emitDisconnected = false)
        ioExecutor.shutdownNow()
        writeExecutor.shutdownNow()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }
}
