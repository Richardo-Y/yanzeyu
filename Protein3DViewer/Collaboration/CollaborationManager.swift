import Foundation
import MultipeerConnectivity
import RealityKit
import SwiftUI

/// 协作消息类型
enum CollaborationMessage: Codable {
    case modelTransform(transform: Transform)
    case userPosition(position: SIMD3<Float>)
    case annotation(annotation: Annotation)
    case joinRequest(userID: String)
    case modelState(state: ModelState)
    case syncRequest(from: String)
}

/// 模型状态
struct ModelState: Codable {
    var transform: Transform
    var scale: SIMD3<Float>
    var annotations: [Annotation]
    var selectedAtoms: Set<Int>
    var currentModel: String? // 当前模型名称
    var modelData: Data? // 新增：模型数据
}

/// 注释结构
struct Annotation: Codable, Identifiable {
    let id: UUID
    let position: SIMD3<Float>
    let text: String
    let authorID: String
    let timestamp: Date
}

/// 协作管理器
@MainActor
class CollaborationManager: NSObject, ObservableObject {
    // MARK: - Properties
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private let serviceType = "protein-viewer"
    
    @Published var connectedPeers: [MCPeerID] = [] {
        didSet {
            print("[CollaborationManager] 当前连接的 peers: \(connectedPeers.map { $0.displayName })")
        }
    }
    @Published var isHosting: Bool = false
    @Published var isConnected: Bool = false {
        didSet {
            print("[CollaborationManager] isConnected 状态变为: \(isConnected)")
        }
    }
    @Published var errorMessage: String?
    @Published var isHost: Bool = false
    @Published var canSync: Bool = false
    @Published var showSyncRequest: Bool = false
    @Published var syncRequestFrom: String = ""
    
    /// 用于获取当前模型状态的闭包，由外部注入
    var currentModelStateProvider: (() -> ModelState?)?
    
    /// 新增：用于获取当前模型数据的闭包
    var currentModelDataProvider: (() -> Data?)?
    
    // MARK: - Initialization
    override init() {
        super.init()
        setupMultipeerConnectivity()
    }
    
    // MARK: - Setup
    private func setupMultipeerConnectivity() {
        let peerID = MCPeerID(displayName: UIDevice.current.name)
        session = MCSession(peer: peerID, securityIdentity: nil, encryptionPreference: .required)
        session?.delegate = self
    }
    
    // MARK: - Public Methods
    func startHosting() {
        guard let session = session else { return }
        
        advertiser = MCNearbyServiceAdvertiser(
            peer: session.myPeerID,
            discoveryInfo: nil,
            serviceType: serviceType
        )
        advertiser?.delegate = self
        advertiser?.startAdvertisingPeer()
        
        isHosting = true
        isHost = true
    }
    
    func stopHosting() {
        advertiser?.stopAdvertisingPeer()
        advertiser = nil
        isHosting = false
    }
    
    func joinSession() {
        guard let session = session else { return }
        
        browser = MCNearbyServiceBrowser(peer: session.myPeerID, serviceType: serviceType)
        browser?.delegate = self
        browser?.startBrowsingForPeers()
        
        isHost = false
    }
    
    func leaveSession() {
        browser?.stopBrowsingForPeers()
        browser = nil
        session?.disconnect()
        isConnected = false
    }
    
    func requestModelSync() {
        guard let session = session, !connectedPeers.isEmpty else { return }
        // 新增：确保所有 peer 都是 .connected 状态
        let allConnected = session.connectedPeers.count == connectedPeers.count
        if !allConnected {
            print("[CollaborationManager] 有 peer 未完全连接，暂不发送同步请求")
            return
        }
        do {
            let message = CollaborationMessage.syncRequest(from: session.myPeerID.displayName)
            let data = try JSONEncoder().encode(message)
            try session.send(data, toPeers: connectedPeers, with: .reliable)
        } catch {
            errorMessage = "发送同步请求失败: \(error.localizedDescription)"
        }
    }
    
    func sendModelState(_ state: ModelState) {
        guard let session = session, !connectedPeers.isEmpty else { return }
        // 新增：确保所有 peer 都是 .connected 状态
        let allConnected = session.connectedPeers.count == connectedPeers.count
        if !allConnected {
            print("[CollaborationManager] 有 peer 未完全连接，暂不发送模型状态")
            return
        }
        do {
            // 获取当前模型数据
            var updatedState = state
            updatedState.modelData = currentModelDataProvider?()
            
            let message = CollaborationMessage.modelState(state: updatedState)
            let data = try JSONEncoder().encode(message)
            try session.send(data, toPeers: connectedPeers, with: .reliable)
        } catch {
            errorMessage = "发送模型状态失败: \(error.localizedDescription)"
        }
    }
    
    func handleSyncRequest(from peerID: MCPeerID, accept: Bool) {
        if accept, let modelState = currentModelStateProvider?() {
            do {
                let data = try JSONEncoder().encode(CollaborationMessage.modelState(state: modelState))
                try session?.send(data, toPeers: [peerID], with: .reliable)
            } catch {
                errorMessage = "发送模型状态失败: \(error.localizedDescription)"
            }
        }
        showSyncRequest = false
    }
}

// MARK: - MCSessionDelegate
extension CollaborationManager: MCSessionDelegate {
    func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in
            switch state {
            case .connected:
                if !connectedPeers.contains(peerID) {
                    connectedPeers.append(peerID)
                }
                isConnected = true

                // 新增：如果是主机，且有模型状态，自动同步给新用户
                if isHosting, let modelState = currentModelStateProvider?() {
                    do {
                        let data = try JSONEncoder().encode(CollaborationMessage.modelState(state: modelState))
                        try session.send(data, toPeers: [peerID], with: .reliable)
                    } catch {
                        errorMessage = "自动同步模型状态失败: \(error.localizedDescription)"
                    }
                }
            case .notConnected:
                connectedPeers.removeAll { $0 == peerID }
                isConnected = !connectedPeers.isEmpty
            case .connecting:
                break
            @unknown default:
                break
            }
        }
    }
    
    func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        // 处理接收到的数据
        if let message = try? JSONDecoder().decode(CollaborationMessage.self, from: data) {
            handleReceivedMessage(message, from: peerID)
        }
    }
    
    func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    
    func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    
    func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
    
    private func handleReceivedMessage(_ message: CollaborationMessage, from peerID: MCPeerID) {
        // 处理接收到的消息
        switch message {
        case .syncRequest(let fromName):
            // 如果是主机，显示确认对话框
            if isHost {
                syncRequestFrom = fromName
                showSyncRequest = true
            }
        case .modelState(let state):
            // 发送通知，包含完整的模型状态
            NotificationCenter.default.post(
                name: .modelStateReceived,
                object: nil,
                userInfo: ["modelState": state]
            )
        case .modelTransform(let transform):
            // 更新模型变换
            break
        case .userPosition(let position):
            // 更新用户位置
            break
        case .annotation(let annotation):
            // 添加注释
            break
        case .joinRequest(let userID):
            // 处理加入请求
            break
        }
    }
}

// MARK: - MCNearbyServiceAdvertiserDelegate
extension CollaborationManager: MCNearbyServiceAdvertiserDelegate {
    func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID, withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        // 处理连接邀请
        invitationHandler(true, session)
    }
}

// MARK: - MCNearbyServiceBrowserDelegate
extension CollaborationManager: MCNearbyServiceBrowserDelegate {
    func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String : String]?) {
        // 发现新的对等点
        browser.invitePeer(peerID, to: session!, withContext: nil, timeout: 30)
    }
    
    func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        // 对等点断开连接
        Task { @MainActor in
            connectedPeers.removeAll { $0 == peerID }
            isConnected = !connectedPeers.isEmpty
        }
    }
}

// 修改：通知名称
extension Notification.Name {
    static let modelStateReceived = Notification.Name("modelStateReceived")
} 