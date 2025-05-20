import SwiftUI
import RealityKit

struct ProteinModelView: View {
    let modelID: UUID
    @EnvironmentObject private var appModel: AppModel
    @State private var viewModel = ProteinViewModel()
    
    var body: some View {
        ZStack {
            // 背景
            //Color.black.opacity(0.01)
                //.edgesIgnoringSafeArea(.all)
            
            // 主内容
            modelContentView
            
            // 状态标签
            statusLabelsView
        }
        .ornament(
            visibility: .automatic,
            attachmentAnchor: .scene(.trailing)
        ) {
            modelControlsOrnament
        }
        // 添加左侧装饰物，包含模型显示控制和测量功能
        .ornament(
            visibility: .automatic,
            attachmentAnchor: .scene(.leading)
        ) {
            displayControlsOrnament
        }
        .onAppear {
            setupOnAppear()
        }
    }
    
    // MARK: - 子视图
    
    // 模型内容视图
    private var modelContentView: some View {
        Group {
            if let modelData = appModel.proteinModels[modelID] {
                // 3D蛋白质模型视图
                proteinModelView(modelData: modelData)
            } else {
                // 显示错误信息
                Text("无法加载模型数据")
                    .foregroundColor(.red)
                    .padding()
                    .background(.regularMaterial)
                    .cornerRadius(10)
            }
        }
    }
    
    // 蛋白质模型视图
    private func proteinModelView(modelData: ProteinModelData) -> some View {
        RealityView { content in
            // 初始化场景
            modelData.proteinViewer.setupRealityView(content: content)
            
            // 更新视图模型
            viewModel.isModelLoaded = true
            
            // 设置初始位置
            if let rootEntity = modelData.proteinViewer.getScene() {
                rootEntity.position = [0, 0, -0.5]
            }
        }
        .gesture(spatialTapGesture(modelData: modelData))
        .gesture(dragGesture(modelData: modelData))
        .gesture(rotationGesture(modelData: modelData))
        .gesture(magnificationGesture(modelData: modelData))
    }
    
    // 状态标签视图
    private var statusLabelsView: some View {
        VStack {
            Spacer()
            
            HStack {
                if appModel.isMeasuring {
                    Text("测量模式")
                        .font(.caption)
                        .padding(8)
                        .background(.ultraThinMaterial)
                        .cornerRadius(8)
                }
                
                if let distance = appModel.measurementDistance {
                    Text(String(format: "距离: %.2f Å", distance))
                        .font(.caption)
                        .padding(8)
                        .background(.ultraThinMaterial)
                        .cornerRadius(8)
                }
            }
            .padding()
        }
    }
    
    // 模型控制装饰物
    private var modelControlsOrnament: some View {
        // 简洁的模型控制工具条
        VStack(spacing: 20) {
            ModelControlButton(
                systemName: "rotate.3d",
                label: "自由旋转",
                isActive: $viewModel.isRotating
            ) {
                viewModel.toggleRotation()
            }
            
            ModelControlButton(
                systemName: "hand.draw",
                label: "移动模型",
                isActive: $viewModel.isMoving
            ) {
                viewModel.toggleMoving()
            }
            
            ModelControlButton(
                systemName: "plus.magnifyingglass",
                label: "缩放",
                isActive: $viewModel.isScaling
            ) {
                viewModel.toggleScaling()
            }
            
            Divider()
            
            ModelControlButton(
                systemName: "house",
                label: "重置位置"
            ) {
                resetModelPosition()
            }
        }
        .padding()
        .glassBackgroundEffect()
    }
    
    // 显示控制装饰物 
    private var displayControlsOrnament: some View {
        VStack(spacing: 20) {
            // 显示模式选择
            displayModeSection
            
            Divider()
            
            // 蛋白质信息部分
            modelInfoSection
            
            Divider()
            
            // 测距功能
            measurementSection
        }
        .padding()
        .frame(width: 280)
        .glassBackgroundEffect()
    }
    
    // 显示模式选择部分
    private var displayModeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("显示模式")
                .font(.headline)
                .foregroundColor(.secondary)
            
            // 自定义的显示模式选择
            VStack(spacing: 12) {
                ForEach(ProteinViewer.DisplayMode.allCases, id: \.self) { mode in
                    displayModeRow(mode)
                }
            }
            
           
            
            
        }
    }
    
    // 显示模式行
    private func displayModeRow(_ mode: ProteinViewer.DisplayMode) -> some View {
        HStack {
            Text(mode.displayName)
                .foregroundColor(appModel.displayMode == mode ? .blue : .primary)
                .font(.body)
            Spacer()
            if appModel.displayMode == mode {
                Image(systemName: "checkmark")
                    .foregroundColor(.blue)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            Task {
                appModel.displayMode = mode
                await appModel.updateDisplayMode(mode)
            }
        }
    }
    
    // 模型信息部分
    private var modelInfoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("模型信息")
                .font(.headline)
                .foregroundColor(.secondary)
            
            if let modelData = appModel.proteinModels[modelID] {
                VStack(alignment: .leading, spacing: 8) {
                    Text("蛋白质名称:")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Text(modelData.name)
                        .font(.body)
                        .foregroundColor(.primary)
                    
                    Text("原子数量: \(modelData.atomCount)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    Text("分子量: \(String(format: "%.1f", modelData.molecularWeight)) Da")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    
                    if modelData.sequence != "未获取序列" {
                        Text("氨基酸序列:")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .padding(.top, 4)
                        
                        Text(modelData.sequence)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(3)
                    }
                }
            } else {
                Text("未加载模型数据")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }
    
    // 测量部分
    private var measurementSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("测量工具")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Button(appModel.isMeasuring ? "结束测量" : "开始测量") {
                appModel.toggleMeasuring()
            }
            .buttonStyle(.borderedProminent)
            .frame(maxWidth: .infinity)
            
            if appModel.isMeasuring {
                Text("请点击两个原子进行测量")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            if let distance = appModel.measurementDistance {
                HStack {
                    Text("原子间距离:")
                    Text(String(format: "%.2f Å", distance))
                        .bold()
                        .foregroundColor(.green)
                }
            }
        }
    }
    
    // 渲染选项部分

    
    // MARK: - 手势处理
    
    // 空间点击手势
    private func spatialTapGesture(modelData: ProteinModelData) -> some Gesture {
        SpatialTapGesture()
            .targetedToAnyEntity()
            .onEnded { value in
                if let entity = value.entity as? ModelEntity {
                    Task {
                        print("用户点击了3D空间中的实体")
                        if let index = getAtomIndex(entity: entity, proteinViewer: modelData.proteinViewer) {
                            print("识别到点击的原子索引: \(index)")
                            handleAtomTap(at: index)
                        } else {
                            print("未能识别点击的原子")
                        }
                    }
                }
            }
    }
    
    // 拖拽手势
    private func dragGesture(modelData: ProteinModelData) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .local)
            .onChanged { value in
                if viewModel.isMoving, let rootEntity = modelData.proteinViewer.getScene() {
                    // 将拖拽转换为3D空间中的移动
                    let sensitivity: Float = 0.005
                    let deltaX = Float(value.translation.width) * sensitivity
                    let deltaY = Float(-value.translation.height) * sensitivity
                    
                    let currentPosition = rootEntity.position
                    rootEntity.position = [
                        currentPosition.x + deltaX,
                        currentPosition.y + deltaY,
                        currentPosition.z
                    ]
                    
                    // 确保模型不会移出视口
                    modelData.proteinViewer.ensureModelInViewport()
                }
            }
    }
    
    // 旋转手势
    private func rotationGesture(modelData: ProteinModelData) -> some Gesture {
        RotationGesture()
            .onChanged { value in
                if viewModel.isRotating, let rootEntity = modelData.proteinViewer.getScene() {
                    let rotation = Float(value.radians)
                    // 围绕Y轴旋转
                    let currentRotation = rootEntity.orientation
                    let additionalRotation = simd_quatf(angle: rotation, axis: [0, 1, 0])
                    rootEntity.orientation = simd_mul(additionalRotation, currentRotation)
                    
                    // 旋转后检查视口边界
                    modelData.proteinViewer.ensureModelInViewport()
                }
            }
    }
    
    // 缩放手势
    private func magnificationGesture(modelData: ProteinModelData) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if viewModel.isScaling {
                    // 使用新的scale方法保持模型居中缩放
                    let scaleFactor = Float(value)
                    modelData.proteinViewer.scale(by: scaleFactor)
                    
                    // 缩放后检查视口边界
                    modelData.proteinViewer.ensureModelInViewport()
                }
            }
    }
    
    // MARK: - 辅助方法
    
    // 应用初始设置
    private func setupOnAppear() {
        // 确保在窗口打开时应用当前的显示设置
        if let modelData = appModel.proteinModels[modelID] {
            Task {
                // 应用当前显示模式
                await appModel.updateDisplayMode(appModel.displayMode)
                
                // 应用当前化学键显示设置
                if !appModel.showBonds {
                    appModel.toggleBonds()
                }
                
                // 重置位置以最佳显示
                await modelData.proteinViewer.resetAndAdaptToScreen()
            }
        }
    }
    
    // 处理原子点击
    private func handleAtomTap(at index: Int) {
        print("处理原子点击，索引: \(index)")
        
        if appModel.isMeasuring {
            print("测量模式：添加测量点")
            appModel.addMeasurementPoint(at: index)
            print("已添加测量点，索引: \(index)，当前测量点数: \(appModel.measurementDistance != nil ? "2" : "1")")
        } else {
            print("选择模式：选择原子")
            appModel.selectAtom(at: index)
        }
    }
    
    // 根据实体获取原子索引
    private func getAtomIndex(entity: ModelEntity, proteinViewer: ProteinViewer) -> Int? {
        // 委托给ProteinViewer获取索引
        return proteinViewer.getEntityAtomIndex(entity)
    }
    
    // 重置模型位置
    private func resetModelPosition() {
        if let modelData = appModel.proteinModels[modelID] {
            // 调用ProteinViewer的自适应方法来重置模型
            Task {
                await modelData.proteinViewer.resetAndAdaptToScreen()
            }
        }
    }
}

// 扩展DisplayMode以支持在UI中显示和循环
extension ProteinViewer.DisplayMode: CaseIterable {
    static var allCases: [ProteinViewer.DisplayMode] {
        [.ballAndStick, .spaceFilling, .proteinRibbon, .proteinSurface]
    }
    
    var displayName: String {
        switch self {
        case .ballAndStick:
            return "球棍模型"
        case .spaceFilling:
            return "空间填充"
        case .proteinRibbon:
            return "飘带模型"
        case .proteinSurface:
            return "表面模型"
        }
    }
}

// 模型控制按钮
struct ModelControlButton: View {
    let systemName: String
    let label: String
    var isActive: Binding<Bool>? = nil
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemName)
                    .font(.system(size: 22))
                    .foregroundColor(isActive?.wrappedValue == true ? .blue : .primary)
                
                Text(label)
                    .font(.caption)
            }
            .frame(width: 60, height: 60)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isActive?.wrappedValue == true ? Color.blue.opacity(0.2) : Color.clear)
            )
        }
    }
    
    init(systemName: String, label: String, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.action = action
    }
    
    init(systemName: String, label: String, isActive: Binding<Bool>, action: @escaping () -> Void) {
        self.systemName = systemName
        self.label = label
        self.isActive = isActive
        self.action = action
    }
}

// 视图模型 - 控制状态
class ProteinViewModel: ObservableObject {
    @Published var isRotating: Bool = false
    @Published var isMoving: Bool = false
    @Published var isScaling: Bool = false
    @Published var isModelLoaded: Bool = false
    
    func toggleRotation() {
        isRotating.toggle()
        if isRotating {
            isMoving = false
            isScaling = false
        }
    }
    
    func toggleMoving() {
        isMoving.toggle()
        if isMoving {
            isRotating = false
            isScaling = false
        }
    }
    
    func toggleScaling() {
        isScaling.toggle()
        if isScaling {
            isRotating = false
            isMoving = false
        }
    }
}

#Preview {
    // 创建一个临时的UUID和AppModel用于预览
    let previewModelID = UUID()
    let appModel = AppModel()
    let previewViewer = ProteinViewer()
    let modelData = ProteinModelData(id: previewModelID, proteinViewer: previewViewer)
    appModel.proteinModels[previewModelID] = modelData
    
    return ProteinModelView(modelID: previewModelID)
        .environmentObject(appModel)
}
