import SwiftUI
import RealityKit

struct CollaborationView: View {
    @EnvironmentObject var appModel: AppModel
    @StateObject private var collaborationManager = CollaborationManager()
    @StateObject private var spaceSynchronizer: SpaceSynchronizer
    @StateObject private var userRepresentation: UserRepresentation
    
    @State private var showJoinAlert = false
    @State private var showHostAlert = false
    
    init() {
        let manager = CollaborationManager()
        _spaceSynchronizer = StateObject(wrappedValue: SpaceSynchronizer(collaborationManager: manager))
        _userRepresentation = StateObject(wrappedValue: UserRepresentation(collaborationManager: manager))
    }
    
    var body: some View {
        VStack {
            // 返回按钮
            HStack {
                Button(action: {
                    appModel.showCollaborationView = false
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