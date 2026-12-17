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
import android.provider.Settings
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
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

class BluetoothTransportPlugin(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        private const val METHOD_CHANNEL = "com.retrolink.arcade/bluetooth"
        private const val EVENT_CHANNEL = "com.retrolink.arcade/bluetooth_events"

        private const val SERVICE_NAME_INSECURE = "JogosClassicos"
        private val SERVICE_UUID_INSECURE: UUID =
            UUID.fromString("7a4b9e20-5c11-4d3e-9f88-2b6c1d4a8e01")

        private const val SERVICE_NAME_SECURE = "JogosClassicosSecure"
        private val SERVICE_UUID_SECURE: UUID =
            UUID.fromString("7a4b9e20-5c11-4d3e-9f88-2b6c1d4a8e02")

        private const val REQUEST_PERMISSIONS_CODE = 1001
        private const val REQUEST_ENABLE_BT = 1002
        private const val REQUEST_DISCOVERABLE_BT = 1003
        private const val MAX_CLIENTS = 3
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private val sendExecutor = Executors.newSingleThreadExecutor()

    private val adapter: BluetoothAdapter? = run {
        val manager = activity.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        @Suppress("DEPRECATION")
        manager?.adapter ?: BluetoothAdapter.getDefaultAdapter()
    }

    @Volatile
    private var eventSink: EventChannel.EventSink? = null

    private val stateLock = Any()
    private val sessionGen = AtomicInteger(0)

    private var insecureServerSocket: BluetoothServerSocket? = null
    private var secureServerSocket: BluetoothServerSocket? = null
    private var pendingClientSocket: BluetoothSocket? = null
    private val activeSockets = ConcurrentHashMap<String, BluetoothSocket>()

    @Volatile
    private var isHostRole = false

    @Volatile
    private var acceptingNewPeers = true

    private val discoveredDevices = ConcurrentHashMap<String, BluetoothDevice>()
    private var discoveryReceiver: BroadcastReceiver? = null

    private var pendingPermissionResult: MethodChannel.Result? = null
    private var pendingEnableResult: MethodChannel.Result? = null
    private var pendingDiscoverableResult: MethodChannel.Result? = null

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

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(adapter != null)
            "isEnabled" -> result.success(adapter?.isEnabled == true)
            "getLocalName" -> handleGetLocalName(result)
            "requestPermissions" -> handleRequestPermissions(result)
            "requestEnable" -> handleRequestEnable(result)
            "requestDiscoverable" -> handleRequestDiscoverable(result)
            "openSettings" -> handleOpenSettings(result)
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
                    result.error("INVALID_ARGS", "ID do aparelho não informado.", null)
                } else {
                    handleConnect(deviceId, result)
                }
            }
            "send" -> {
                val data = call.argument<String>("data")
                val targetPeerId = call.argument<String>("peerId")
                val excludePeerId = call.argument<String>("excludePeerId")
                if (data == null) {
                    result.error("INVALID_ARGS", "Mensagem vazia.", null)
                } else {
                    handleSend(data, targetPeerId, excludePeerId, result)
                }
            }
            "setAcceptingNewPeers" -> {
                acceptingNewPeers = call.argument<Boolean>("accepting") ?: true
                result.success(true)
            }
            "disconnect" -> {
                handleDisconnect()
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
            listOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION
            )
        }
    }

    private fun missingPermissions(): List<String> {
        return requiredPermissions().filter { permission ->
            ContextCompat.checkSelfPermission(activity, permission) !=
                PackageManager.PERMISSION_GRANTED
        }
    }

    private fun hasAllPermissions(): Boolean = missingPermissions().isEmpty()

    private fun hasConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.BLUETOOTH_CONNECT
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasScanPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.BLUETOOTH_SCAN
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED ||
                ContextCompat.checkSelfPermission(
                    activity,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun hasAdvertisePermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            activity,
            Manifest.permission.BLUETOOTH_ADVERTISE
        ) == PackageManager.PERMISSION_GRANTED
    }

    @SuppressLint("MissingPermission")
    private fun handleGetLocalName(result: MethodChannel.Result) {
        if (adapter == null || !hasConnectPermission()) {
            result.success(null)
            return
        }
        val name = try {
            adapter.name?.takeIf { it.isNotBlank() }
        } catch (_: SecurityException) {
            null
        }
        result.success(name)
    }

    private fun handleRequestPermissions(result: MethodChannel.Result) {
        val missing = missingPermissions()
        if (missing.isEmpty()) {
            result.success(true)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            activity,
            missing.toTypedArray(),
            REQUEST_PERMISSIONS_CODE
        )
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
        pending?.success(granted || hasAllPermissions())
        return true
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun handleRequestEnable(result: MethodChannel.Result) {
        if (adapter == null) {
            result.success(false)
            return
        }
        if (adapter.isEnabled) {
            result.success(true)
            return
        }
        if (!hasConnectPermission()) {
            result.success(false)
            return
        }
        pendingEnableResult?.success(false)
        pendingEnableResult = result
        try {
            val intent = Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)
            activity.startActivityForResult(intent, REQUEST_ENABLE_BT)
        } catch (_: Exception) {
            pendingEnableResult = null
            result.success(false)
        }
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun handleRequestDiscoverable(result: MethodChannel.Result) {
        if (adapter == null || !hasAdvertisePermission() || !hasConnectPermission()) {
            result.success(false)
            return
        }
        pendingDiscoverableResult?.success(false)
        pendingDiscoverableResult = result
        try {
            val intent = Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE).apply {
                putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, 300)
            }
            activity.startActivityForResult(intent, REQUEST_DISCOVERABLE_BT)
        } catch (_: Exception) {
            pendingDiscoverableResult = null
            result.success(false)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        return when (requestCode) {
            REQUEST_ENABLE_BT -> {
                val pending = pendingEnableResult
                pendingEnableResult = null
                val enabled = resultCode == Activity.RESULT_OK || adapter?.isEnabled == true
                pending?.success(enabled)
                true
            }
            REQUEST_DISCOVERABLE_BT -> {
                val pending = pendingDiscoverableResult
                pendingDiscoverableResult = null
                val allowed = resultCode != Activity.RESULT_CANCELED
                pending?.success(allowed)
                true
            }
            else -> false
        }
    }

    private fun handleOpenSettings(result: MethodChannel.Result) {
        try {
            val intent = Intent(Settings.ACTION_BLUETOOTH_SETTINGS)
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    @SuppressLint("MissingPermission")
    private fun safeDeviceName(device: BluetoothDevice, extraName: String? = null): String {
        if (!extraName.isNullOrBlank()) {
            return extraName.trim()
        }
        if (hasConnectPermission()) {
            try {
                val name = device.name
                if (!name.isNullOrBlank()) {
                    return name.trim()
                }
            } catch (_: SecurityException) {
                // Fallback to hardware address below.
            }
        }
        return device.address
    }

    @SuppressLint("MissingPermission")
    private fun handleGetBondedDevices(result: MethodChannel.Result) {
        if (adapter == null || !hasConnectPermission()) {
            result.success(emptyList<Map<String, Any>>())
            return
        }
        val list = try {
            adapter.bondedDevices.orEmpty().map { device ->
                discoveredDevices[device.address] = device
                mapOf(
                    "id" to device.address,
                    "name" to safeDeviceName(device),
                    "address" to device.address,
                    "bonded" to true
                )
            }
        } catch (_: SecurityException) {
            emptyList()
        }
        result.success(list)
    }

    @SuppressLint("MissingPermission")
    private fun handleStartHosting(result: MethodChannel.Result) {
        val btAdapter = adapter
        if (btAdapter == null) {
            result.error("BT_UNAVAILABLE", "Este aparelho não possui Bluetooth.", null)
            return
        }
        if (!hasConnectPermission() || !hasAdvertisePermission()) {
            result.error(
                "BT_PERMISSION",
                "Permissões de Bluetooth são necessárias para abrir a sala.",
                null
            )
            return
        }
        if (!btAdapter.isEnabled) {
            result.error(
                "BT_DISABLED",
                "O Bluetooth está desligado. Ligue o Bluetooth e tente novamente.",
                null
            )
            return
        }

        stopDiscoveryInternal()
        val myGen = sessionGen.incrementAndGet()
        synchronized(stateLock) {
            closeAllSocketsLocked()
            isHostRole = true
            acceptingNewPeers = true
        }

        var openedInsecure: BluetoothServerSocket? = null
        var openedSecure: BluetoothServerSocket? = null
        var lastException: Exception? = null

        try {
            openedInsecure = btAdapter.listenUsingInsecureRfcommWithServiceRecord(
                SERVICE_NAME_INSECURE,
                SERVICE_UUID_INSECURE
            )
        } catch (e: Exception) {
            lastException = e
        }

        try {
            openedSecure = btAdapter.listenUsingRfcommWithServiceRecord(
                SERVICE_NAME_SECURE,
                SERVICE_UUID_SECURE
            )
        } catch (e: Exception) {
            if (lastException == null) lastException = e
        }

        if (openedInsecure == null && openedSecure == null) {
            synchronized(stateLock) { isHostRole = false }
            val msg = "Não foi possível abrir a sala Bluetooth: ${lastException?.message ?: "erro desconhecido"}"
            emitError(msg)
            emitState("disconnected")
            result.error("HOST_FAILED", msg, null)
            return
        }

        synchronized(stateLock) {
            if (myGen != sessionGen.get()) {
                runCatching { openedInsecure?.close() }
                runCatching { openedSecure?.close() }
                result.error("CANCELLED", "Sessão substituída antes de iniciar.", null)
                return
            }
            insecureServerSocket = openedInsecure
            secureServerSocket = openedSecure
        }

        openedInsecure?.let { startAcceptLoop(it, myGen, "BT-Accept-Insecure") }
        openedSecure?.let { startAcceptLoop(it, myGen, "BT-Accept-Secure") }

        emitState("hosting")
        result.success(true)
    }

    private fun startAcceptLoop(
        serverSocket: BluetoothServerSocket,
        myGen: Int,
        threadName: String
    ) {
        Thread({
            try {
                while (myGen == sessionGen.get()) {
                    val accepted = serverSocket.accept() ?: continue
                    onSocketEstablished(accepted, myGen)
                }
            } catch (e: IOException) {
                val unexpected = synchronized(stateLock) {
                    myGen == sessionGen.get() && activeSockets.isEmpty()
                }
                if (unexpected) {
                    val otherStillListening = synchronized(stateLock) {
                        val other = if (serverSocket === insecureServerSocket) {
                            secureServerSocket
                        } else {
                            insecureServerSocket
                        }
                        if (serverSocket === insecureServerSocket) {
                            insecureServerSocket = null
                        } else if (serverSocket === secureServerSocket) {
                            secureServerSocket = null
                        }
                        other != null
                    }
                    if (!otherStillListening) {
                        emitError("A escuta Bluetooth foi encerrada: ${e.message ?: "conexão fechada"}")
                        emitState("disconnected")
                    }
                }
            } finally {
                runCatching { serverSocket.close() }
            }
        }, threadName).apply {
            isDaemon = true
            start()
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleStartDiscovery(result: MethodChannel.Result) {
        val btAdapter = adapter
        if (btAdapter == null) {
            result.error("BT_UNAVAILABLE", "Este aparelho não possui Bluetooth.", null)
            return
        }
        if (!hasScanPermission() || !hasConnectPermission()) {
            result.error(
                "BT_PERMISSION",
                "Permissões de Bluetooth/Localização são necessárias para procurar aparelhos.",
                null
            )
            return
        }
        if (!btAdapter.isEnabled) {
            result.error(
                "BT_DISABLED",
                "O Bluetooth está desligado. Ligue o Bluetooth e tente novamente.",
                null
            )
            return
        }

        stopDiscoveryInternal()

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context?, intent: Intent?) {
                val action = intent?.action ?: return
                when (action) {
                    BluetoothDevice.ACTION_FOUND,
                    BluetoothDevice.ACTION_NAME_CHANGED -> {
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
                            val extraName = intent.getStringExtra(BluetoothDevice.EXTRA_NAME)
                            discoveredDevices[device.address] = device
                            val bonded = try {
                                device.bondState == BluetoothDevice.BOND_BONDED
                            } catch (_: SecurityException) {
                                false
                            }
                            emitEvent(
                                mapOf(
                                    "event" to "peer_found",
                                    "id" to device.address,
                                    "name" to safeDeviceName(device, extraName),
                                    "address" to device.address,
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
            addAction(BluetoothDevice.ACTION_NAME_CHANGED)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_EXPORTED)
        } else {
            activity.registerReceiver(receiver, filter)
        }
        discoveryReceiver = receiver

        try {
            if (btAdapter.isDiscovering) {
                btAdapter.cancelDiscovery()
            }
            val started = btAdapter.startDiscovery()
            if (!started) {
                emitError("Não foi possível iniciar a busca Bluetooth neste aparelho.")
            }
            result.success(started)
        } catch (e: SecurityException) {
            stopDiscoveryInternal()
            result.error("BT_PERMISSION", "Permissão negada para buscar aparelhos.", e.message)
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopDiscoveryInternal() {
        discoveryReceiver?.let { receiver ->
            runCatching { activity.unregisterReceiver(receiver) }
        }
        discoveryReceiver = null
        if (adapter != null && hasScanPermission()) {
            try {
                if (adapter.isDiscovering) {
                    adapter.cancelDiscovery()
                }
            } catch (_: SecurityException) {
                // Ignored cleanly.
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun handleConnect(deviceId: String, result: MethodChannel.Result) {
        val btAdapter = adapter
        if (btAdapter == null) {
            result.error("BT_UNAVAILABLE", "Este aparelho não possui Bluetooth.", null)
            return
        }
        if (!hasConnectPermission()) {
            result.error(
                "BT_PERMISSION",
                "Permissão BLUETOOTH_CONNECT necessária para conectar.",
                null
            )
            return
        }
        if (!btAdapter.isEnabled) {
            result.error(
                "BT_DISABLED",
                "O Bluetooth está desligado. Ligue o Bluetooth e tente novamente.",
                null
            )
            return
        }

        val device = try {
            discoveredDevices[deviceId] ?: btAdapter.getRemoteDevice(deviceId)
        } catch (_: IllegalArgumentException) {
            result.error("INVALID_PEER", "Endereço Bluetooth inválido: $deviceId", null)
            return
        }

        val myGen = sessionGen.incrementAndGet()
        synchronized(stateLock) {
            isHostRole = false
            acceptingNewPeers = false
            closeAllSocketsLocked()
        }
        stopDiscoveryInternal()

        val peerName = safeDeviceName(device)
        emitState("connecting", peerName = peerName, peerId = device.address)
        result.success(true)

        Thread({
            try {
                // Let the Android Bluetooth stack settle after cancelDiscovery() before RFCOMM connect().
                Thread.sleep(300)
            } catch (_: InterruptedException) {
                return@Thread
            }
            if (myGen != sessionGen.get()) return@Thread

            var lastError: IOException? = null
            var connected: BluetoothSocket? = null

            // Attempt 1: Insecure RFCOMM (works reliably without prior OS pairing).
            try {
                val insecure = device.createInsecureRfcommSocketToServiceRecord(SERVICE_UUID_INSECURE)
                synchronized(stateLock) {
                    if (myGen != sessionGen.get()) {
                        runCatching { insecure.close() }
                        return@Thread
                    }
                    pendingClientSocket = insecure
                }
                insecure.connect()
                connected = insecure
            } catch (e: IOException) {
                lastError = e
                synchronized(stateLock) {
                    runCatching { pendingClientSocket?.close() }
                    pendingClientSocket = null
                }
            }

            // Attempt 2: Secure RFCOMM fallback (if devices are already paired or OEM prefers bonded channel).
            if (connected == null && myGen == sessionGen.get()) {
                try {
                    val secure = device.createRfcommSocketToServiceRecord(SERVICE_UUID_SECURE)
                    synchronized(stateLock) {
                        if (myGen != sessionGen.get()) {
                            runCatching { secure.close() }
                            return@Thread
                        }
                        pendingClientSocket = secure
                    }
                    secure.connect()
                    connected = secure
                } catch (e: IOException) {
                    lastError = e
                    synchronized(stateLock) {
                        runCatching { pendingClientSocket?.close() }
                        pendingClientSocket = null
                    }
                }
            }

            if (myGen != sessionGen.get()) {
                runCatching { connected?.close() }
                return@Thread
            }

            val established = connected
            if (established != null) {
                onSocketEstablished(established, myGen)
            } else {
                emitError(
                    "Falha ao conectar em $peerName. Confira se o outro celular abriu a sala Bluetooth no Jogos Clássicos, está próximo e visível. (${lastError?.message ?: "sem resposta"})"
                )
                emitState("disconnected")
            }
        }, "BT-Connect").apply {
            isDaemon = true
            start()
        }
    }

    @SuppressLint("MissingPermission")
    private fun onSocketEstablished(socket: BluetoothSocket, myGen: Int): Boolean {
        val peerId = socket.remoteDevice.address
        val peerName = safeDeviceName(socket.remoteDevice)
        synchronized(stateLock) {
            if (myGen != sessionGen.get()) {
                runCatching { socket.close() }
                return false
            }
            if (isHostRole) {
                if (!acceptingNewPeers || activeSockets.size >= MAX_CLIENTS) {
                    runCatching { socket.close() }
                    return false
                }
                activeSockets.remove(peerId)?.let { old ->
                    runCatching { old.close() }
                }
            } else {
                pendingClientSocket = null
                activeSockets.values.forEach { old ->
                    runCatching { old.close() }
                }
                activeSockets.clear()
            }
            activeSockets[peerId] = socket
        }

        stopDiscoveryInternal()
        startReaderThread(peerId, socket, myGen)
        emitEvent(
            mapOf(
                "event" to "peer_connected",
                "peerId" to peerId,
                "peerName" to peerName
            )
        )
        emitState("connected", peerName = peerName, peerId = peerId)
        return true
    }

    private fun startReaderThread(peerId: String, socket: BluetoothSocket, myGen: Int) {
        Thread({
            try {
                val reader = BufferedReader(InputStreamReader(socket.inputStream, Charsets.UTF_8))
                while (myGen == sessionGen.get()) {
                    val line = reader.readLine() ?: break
                    if (line.isNotEmpty()) {
                        emitEvent(
                            mapOf(
                                "event" to "message",
                                "peerId" to peerId,
                                "data" to line
                            )
                        )
                    }
                }
            } catch (_: IOException) {
                // Socket closed or remote side left cleanly.
            } finally {
                var removedActive = false
                var nowEmpty = false
                var stillHosting = false
                synchronized(stateLock) {
                    if (activeSockets[peerId] === socket) {
                        activeSockets.remove(peerId)
                        removedActive = myGen == sessionGen.get()
                    }
                    runCatching { socket.close() }
                    nowEmpty = activeSockets.isEmpty()
                    stillHosting = isHostRole &&
                        (insecureServerSocket != null || secureServerSocket != null)
                }
                if (removedActive) {
                    emitEvent(
                        mapOf(
                            "event" to "peer_disconnected",
                            "peerId" to peerId
                        )
                    )
                    if (nowEmpty) {
                        emitState(if (stillHosting) "hosting" else "disconnected")
                    }
                }
            }
        }, "BT-Reader-$peerId").apply {
            isDaemon = true
            start()
        }
    }

    private fun handleSend(
        data: String,
        targetPeerId: String?,
        excludePeerId: String?,
        result: MethodChannel.Result
    ) {
        val targets = synchronized(stateLock) {
            when {
                !targetPeerId.isNullOrBlank() -> {
                    val sock = activeSockets[targetPeerId]
                    if (sock != null && sock.isConnected) {
                        listOf(targetPeerId to sock)
                    } else {
                        emptyList()
                    }
                }
                !excludePeerId.isNullOrBlank() -> {
                    activeSockets.entries
                        .filter { it.key != excludePeerId && it.value.isConnected }
                        .map { it.key to it.value }
                }
                else -> {
                    activeSockets.entries
                        .filter { it.value.isConnected }
                        .map { it.key to it.value }
                }
            }
        }

        if (targets.isEmpty()) {
            val hasAnyConnected = synchronized(stateLock) { activeSockets.isNotEmpty() }
            if (!excludePeerId.isNullOrBlank() && hasAnyConnected) {
                result.success(true)
            } else {
                result.error("NOT_CONNECTED", "Nenhum aparelho conectado.", null)
            }
            return
        }

        val genAtEnqueue = sessionGen.get()
        val payload = (data + "\n").toByteArray(Charsets.UTF_8)
        sendExecutor.execute {
            var anySuccess = false
            var firstError: IOException? = null
            for ((peerId, socket) in targets) {
                try {
                    synchronized(socket) {
                        socket.outputStream.write(payload)
                        socket.outputStream.flush()
                    }
                    anySuccess = true
                } catch (e: IOException) {
                    if (firstError == null) firstError = e
                    var removed = false
                    var nowEmpty = false
                    var stillHosting = false
                    synchronized(stateLock) {
                        if (activeSockets[peerId] === socket) {
                            activeSockets.remove(peerId)
                            removed = genAtEnqueue == sessionGen.get()
                        }
                        runCatching { socket.close() }
                        nowEmpty = activeSockets.isEmpty()
                        stillHosting = isHostRole &&
                            (insecureServerSocket != null || secureServerSocket != null)
                    }
                    if (removed) {
                        emitEvent(
                            mapOf(
                                "event" to "peer_disconnected",
                                "peerId" to peerId
                            )
                        )
                        if (nowEmpty) {
                            emitError("Conexão Bluetooth perdida ao enviar dados: ${e.message ?: "desconectado"}")
                            emitState(if (stillHosting) "hosting" else "disconnected")
                        }
                    }
                }
            }

            mainHandler.post {
                if (anySuccess) {
                    result.success(true)
                } else {
                    result.error(
                        "SEND_ERROR",
                        firstError?.message ?: "Erro ao enviar mensagem.",
                        null
                    )
                }
            }
        }
    }

    private fun handleDisconnect() {
        sessionGen.incrementAndGet()
        stopDiscoveryInternal()
        synchronized(stateLock) {
            isHostRole = false
            acceptingNewPeers = true
            closeAllSocketsLocked()
        }
        emitState("disconnected")
    }

    private fun closeAllSocketsLocked() {
        runCatching { pendingClientSocket?.close() }
        pendingClientSocket = null
        activeSockets.values.forEach { sock ->
            runCatching { sock.close() }
        }
        activeSockets.clear()
        runCatching { insecureServerSocket?.close() }
        insecureServerSocket = null
        runCatching { secureServerSocket?.close() }
        secureServerSocket = null
    }

    private fun emitEvent(payload: Map<String, Any?>) {
        mainHandler.post {
            eventSink?.success(payload)
        }
    }

    private fun emitState(state: String, peerName: String? = null, peerId: String? = null) {
        val payload = mutableMapOf<String, Any?>(
            "event" to "state",
            "state" to state
        )
        if (peerName != null) payload["peerName"] = peerName
        if (peerId != null) payload["peerId"] = peerId
        emitEvent(payload)
    }

    private fun emitError(message: String) {
        emitEvent(mapOf("event" to "error", "message" to message))
    }

    fun dispose() {
        handleDisconnect()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        pendingPermissionResult = null
        pendingEnableResult = null
        pendingDiscoverableResult = null
        sendExecutor.shutdownNow()
    }
}
