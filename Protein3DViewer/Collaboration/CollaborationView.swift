import SwiftUI
import RealityKit

struct CollaborationView: View {
    @EnvironmentObject var appModel: AppModel
    @StateObject private var collaborationManager = CollaborationManager()
    @StateObject private var spaceSynchronizer: SpaceSynchronizer
    @StateObject private var userRepresentation: UserRepresentation
    
    @State private var showJoinAlert = false
    @State private var showHostAlert = false
    @State private var showExitConfirmation = false
    
    init() {
        let manager = CollaborationManager()
        _collaborationManager = StateObject(wrappedValue: manager)
        _spaceSynchronizer = StateObject(wrappedValue: SpaceSynchronizer(collaborationManager: manager))
        _userRepresentation = StateObject(wrappedValue: UserRepresentation(collaborationManager: manager))
    }
    
    var body: some View {
        VStack {
            // 返回按钮
            HStack {
                Button(action: {
                    if collaborationManager.isConnected {
                        showExitConfirmation = true
                    } else {
                        appModel.showCollaborationView = false
                    }
                }) {
                    Label("返回", systemImage: "chevron.left")
                        .font(.system(size: 20, weight: .medium))
                }
                .buttonStyle(.bordered)
                .padding(.leading)
                Spacer()
            }
            // 状态显示
            statusView
            
            // 控制按钮
            controlButtons
            
            // 用户列表
            userListView
        }
        .padding()
        .alert("加入会话", isPresented: $showJoinAlert) {
            Button("确定") {
                collaborationManager.joinSession()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("正在搜索可用的协作会话...")
        }
        
        .alert("创建会话", isPresented: $showHostAlert) {
            Button("确定") {
                collaborationManager.startHosting()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将创建一个新的协作会话")
        }
        
        .alert("退出协作", isPresented: $showExitConfirmation) {
            Button("仅退出界面") {
                appModel.showCollaborationView = false
            }
            
            Button("离开会话", role: .destructive) {
                collaborationManager.leaveSession()
                appModel.showCollaborationView = false
            }
            
            Button("取消", role: .cancel) {}
        }
        
        // 新增：同步请求确认对话框
        .alert("同步请求", isPresented: $collaborationManager.showSyncRequest) {
            Button("接受") {
                if let peer = collaborationManager.connectedPeers.first {
                    collaborationManager.handleSyncRequest(from: peer, accept: true)
                }
            }
            Button("拒绝", role: .cancel) {
                if let peer = collaborationManager.connectedPeers.first {
                    collaborationManager.handleSyncRequest(from: peer, accept: false)
                }
            }
        } message: {
            Text("\(collaborationManager.syncRequestFrom) 请求同步当前模型")
        }
    }
    
    // MARK: - Subviews
    private var statusView: some View {
        HStack {
            Image(systemName: collaborationManager.isConnected ? "circle.fill" : "circle")
                .foregroundColor(collaborationManager.isConnected ? .green : .red)
            
            Text(collaborationManager.isConnected ? "已连接" : "未连接")
                .foregroundColor(collaborationManager.isConnected ? .green : .red)
            
            if let error = collaborationManager.errorMessage {
                Text(error)
                    .foregroundColor(.red)
            }
        }
    }
    
    private var controlButtons: some View {
        HStack {
            Button(action: {
                showHostAlert = true
            }) {
                Label("创建会话", systemImage: "plus.circle")
            }
            .disabled(collaborationManager.isHosting)
            
            Button(action: {
                showJoinAlert = true
            }) {
                Label("加入会话", systemImage: "person.2.circle")
            }
            .disabled(collaborationManager.isConnected)
            
            Button(action: {
                collaborationManager.leaveSession()
            }) {
                Label("离开会话", systemImage: "xmark.circle")
            }
            .disabled(!collaborationManager.isConnected)
            
            if collaborationManager.isConnected && !collaborationManager.isHost {
                Button(action: {
                    collaborationManager.requestModelSync()
                }) {
                    Label("同步模型", systemImage: "arrow.triangle.2.circlepath")
                }
            }
        }
    }
    
    private var userListView: some View {
        List {
            ForEach(Array(userRepresentation.connectedUsers.values), id: \.id) { user in
                HStack {
                    Circle()
                        .fill(.blue)
                        .frame(width: 10, height: 10)
                    
                    Text(user.name)
                    
                    Spacer()
                    
                    Text("在线")
                        .foregroundColor(.green)
                }
            }
        }
    }
} 
