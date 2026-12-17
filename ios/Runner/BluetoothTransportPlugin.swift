import Flutter
import Foundation
import MultipeerConnectivity
import UIKit

public class BluetoothTransportPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private static let methodChannelName = "com.retrolink.arcade/bluetooth"
    private static let eventChannelName = "com.retrolink.arcade/bluetooth_events"
    private static let serviceType = "retrolink-arc"
    private static let maxClients = 3

    private var eventSink: FlutterEventSink?
    private var localPeerID: MCPeerID
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var discoveredPeers: [String: MCPeerID] = [:]
    private var connectedPeerID: MCPeerID?
    private var isHost: Bool = false
    private var acceptingNewPeers: Bool = true

    override init() {
        self.localPeerID = MCPeerID(displayName: UIDevice.current.name)
        super.init()
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = BluetoothTransportPlugin()
        let methodChannel = FlutterMethodChannel(
            name: methodChannelName,
            binaryMessenger: registrar.messenger()
        )
        let eventChannel = FlutterEventChannel(
            name: eventChannelName,
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(instance, channel: methodChannel)
        eventChannel.setStreamHandler(instance)
    }

    public func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        self.eventSink = events
        return nil
    }

    public func onCancel(withArguments arguments: Any?) -> FlutterError? {
        self.eventSink = nil
        return nil
    }

    private func emitEvent(_ payload: [String: Any?]) {
        DispatchQueue.main.async { [weak self] in
            self?.eventSink?(payload)
        }
    }

    private func emitState(_ state: String, peerName: String? = nil, peerId: String? = nil) {
        var payload: [String: Any?] = [
            "event": "state",
            "state": state
        ]
        if let peerName = peerName { payload["peerName"] = peerName }
        if let peerId = peerId { payload["peerId"] = peerId }
        emitEvent(payload)
    }

    private func emitError(_ message: String) {
        emitEvent(["event": "error", "message": message])
    }

    private func resetSession() {
        advertiser?.stopAdvertisingPeer()
        advertiser?.delegate = nil
        advertiser = nil

        browser?.stopBrowsingForPeers()
        browser?.delegate = nil
        browser = nil

        session?.disconnect()
        session?.delegate = nil
        session = nil
        connectedPeerID = nil
        isHost = false
        acceptingNewPeers = true
    }

    private func ensureSession() -> MCSession {
        if let existing = session {
            return existing
        }
        let newSession = MCSession(peer: localPeerID, securityIdentity: nil, encryptionPreference: .optional)
        newSession.delegate = self
        session = newSession
        return newSession
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "isAvailable":
            result(true)
        case "isEnabled":
            result(true)
        case "requestPermissions":
            result(true)
        case "requestDiscoverable":
            result(true)
        case "getBondedDevices":
            result([])
        case "startHosting":
            resetSession()
            isHost = true
            acceptingNewPeers = true
            _ = ensureSession()
            let adv = MCNearbyServiceAdvertiser(peer: localPeerID, discoveryInfo: ["app": "retrolink"], serviceType: BluetoothTransportPlugin.serviceType)
            adv.delegate = self
            adv.startAdvertisingPeer()
            advertiser = adv
            emitState("hosting")
            result(true)
        case "startDiscovery":
            discoveredPeers.removeAll()
            browser?.stopBrowsingForPeers()
            browser?.delegate = nil
            let brw = MCNearbyServiceBrowser(peer: localPeerID, serviceType: BluetoothTransportPlugin.serviceType)
            brw.delegate = self
            brw.startBrowsingForPeers()
            browser = brw
            result(true)
        case "stopDiscovery":
            browser?.stopBrowsingForPeers()
            browser?.delegate = nil
            browser = nil
            result(true)
        case "connect":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String,
                  let targetPeer = discoveredPeers[deviceId] else {
                result(FlutterError(code: "INVALID_PEER", message: "Dispositivo não encontrado.", details: nil))
                return
            }
            isHost = false
            acceptingNewPeers = false
            let activeSession = ensureSession()
            let activeBrowser = browser ?? MCNearbyServiceBrowser(peer: localPeerID, serviceType: BluetoothTransportPlugin.serviceType)
            activeBrowser.invitePeer(targetPeer, to: activeSession, withContext: nil, timeout: 20)
            emitState("connecting", peerName: targetPeer.displayName, peerId: deviceId)
            result(true)
        case "send":
            guard let args = call.arguments as? [String: Any],
                  let dataStr = args["data"] as? String,
                  let activeSession = session,
                  !activeSession.connectedPeers.isEmpty,
                  let data = dataStr.data(using: .utf8) else {
                result(FlutterError(code: "NOT_CONNECTED", message: "Nenhum aparelho conectado.", details: nil))
                return
            }
            var targetPeers = activeSession.connectedPeers
            if let targetPeerId = args["peerId"] as? String, !targetPeerId.isEmpty {
                targetPeers = targetPeers.filter { $0.displayName == targetPeerId }
            } else if let excludePeerId = args["excludePeerId"] as? String, !excludePeerId.isEmpty {
                targetPeers = targetPeers.filter { $0.displayName != excludePeerId }
            }
            if targetPeers.isEmpty {
                result(true)
                return
            }
            do {
                try activeSession.send(data, toPeers: targetPeers, with: .reliable)
                result(true)
            } catch {
                result(FlutterError(code: "SEND_ERROR", message: error.localizedDescription, details: nil))
            }
        case "setAcceptingNewPeers":
            let args = call.arguments as? [String: Any]
            acceptingNewPeers = (args?["accepting"] as? Bool) ?? true
            if isHost {
                if acceptingNewPeers && (session?.connectedPeers.count ?? 0) < BluetoothTransportPlugin.maxClients {
                    advertiser?.startAdvertisingPeer()
                } else {
                    advertiser?.stopAdvertisingPeer()
                }
            }
            result(true)
        case "disconnect":
            resetSession()
            emitState("disconnected")
            result(true)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
}

extension BluetoothTransportPlugin: MCSessionDelegate {
    public func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        switch state {
        case .connected:
            connectedPeerID = peerID
            if !isHost || !acceptingNewPeers || session.connectedPeers.count >= BluetoothTransportPlugin.maxClients {
                advertiser?.stopAdvertisingPeer()
            }
            browser?.stopBrowsingForPeers()
            emitEvent([
                "event": "peer_connected",
                "peerId": peerID.displayName,
                "peerName": peerID.displayName
            ])
            emitState("connected", peerName: peerID.displayName, peerId: peerID.displayName)
        case .connecting:
            emitState("connecting", peerName: peerID.displayName, peerId: peerID.displayName)
        case .notConnected:
            emitEvent([
                "event": "peer_disconnected",
                "peerId": peerID.displayName
            ])
            if session.connectedPeers.isEmpty {
                connectedPeerID = nil
                emitState(isHost ? "hosting" : "disconnected")
            }
        @unknown default:
            break
        }
    }

    public func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        guard let raw = String(data: data, encoding: .utf8) else { return }
        for line in raw.components(separatedBy: .newlines) where !line.isEmpty {
            emitEvent(["event": "message", "peerId": peerID.displayName, "data": line])
        }
    }

    public func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    public func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    public func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension BluetoothTransportPlugin: MCNearbyServiceAdvertiserDelegate {
    public func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let activeSession = ensureSession()
        if !acceptingNewPeers || activeSession.connectedPeers.count >= BluetoothTransportPlugin.maxClients {
            invitationHandler(false, nil)
            return
        }
        invitationHandler(true, activeSession)
    }

    public func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        emitError("Erro ao anunciar sala: \(error.localizedDescription)")
    }
}

extension BluetoothTransportPlugin: MCNearbyServiceBrowserDelegate {
    public func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let id = peerID.displayName
        discoveredPeers[id] = peerID
        emitEvent([
            "event": "peer_found",
            "id": id,
            "name": peerID.displayName,
            "bonded": false
        ])
    }

    public func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {}

    public func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        emitError("Erro ao buscar aparelhos: \(error.localizedDescription)")
    }
}
