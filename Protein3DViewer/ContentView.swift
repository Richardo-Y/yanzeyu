//
//  ContentView.swift
//  Protein3DViewer
//
//  Created by 123 on 2025/4/16.
//

import SwiftUI
import RealityKit
import RealityKitContent
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppModel.self) private var appModel
    @StateObject private var proteinViewer = ProteinViewer()
    @State private var showFileImporter = false
    @State private var errorMessage: String?
    @State private var showError = false
    @State private var selectedAtomIndex: Int?
    @State private var displayMode: ProteinViewer.DisplayMode = .ballAndStick
    @State private var showBonds = true
    @State private var isMeasuring = false
    @State private var measurementDistance: Float?
    @State private var scale: Float = 1.0
    @State private var rotation = simd_quatf(angle: 0, axis: [0, 1, 0])
    @State private var modelLoaded = false
    @State private var isLoading = false
    @State private var showSuccessMessage = false
    @State private var lowQualityMode = true // 默认低质量模式
    
    var body: some View {
        VStack {
            ZStack {
                // 3D视图 - 使用单一RealityView
                RealityView { content in
                    print("初始化RealityView")
                    // 使用ProteinViewer的方法安全设置场景
                    proteinViewer.setupRealityView(content: content)
                }
                .id(modelLoaded) // 使用id强制重建，避免更新问题
                .gesture(
                    SpatialTapGesture()
                        .targetedToAnyEntity()
                        .onEnded { value in
                            if let entity = value.entity as? ModelEntity {
                                Task { @MainActor in
                                    handleTap(entity: entity)
                                }
                            }
                        }
                )
                .gesture(
                    DragGesture()
                        .onChanged { value in
                            let sensitivity: Float = 0.01
                            let deltaX = Float(value.translation.width) * sensitivity
                            // 暂时只使用水平旋转
                            rotation = simd_quatf(angle: deltaX, axis: [0, 1, 0]) * rotation
                            if let scene = proteinViewer.getScene() {
                                scene.orientation = rotation
                            }
                        }
                )
                .gesture(
                    MagnificationGesture()
                        .onChanged { value in
                            // 实现缩放逻辑
                            let newScale = Float(value)
                            if let scene = proteinViewer.getScene() {
                                scene.scale = [newScale, newScale, newScale]
                            }
                            scale = newScale
                        }
                )
                
                // 状态反馈覆盖层
                if isLoading {
                    ProgressView("正在加载模型...")
                        .padding()
                        .background(.regularMaterial)
                        .cornerRadius(10)
                } else if !modelLoaded {
                    Text("请加载PDB文件")
                        .font(.headline)
                        .foregroundColor(.secondary)
                        .padding()
                        .background(.regularMaterial)
                        .cornerRadius(10)
                } else if showSuccessMessage {
                    Text("模型已加载")
                        .font(.headline)
                        .foregroundColor(.green)
                        .padding()
                        .background(.regularMaterial)
                        .cornerRadius(10)
                        .onAppear {
                            // 3秒后自动隐藏
                            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                withAnimation {
                                    showSuccessMessage = false
                                }
                            }
                        }
                }
            }
            
            // 控制面板
            VStack {
                HStack {
                    Button("打开PDB文件") {
                        showFileImporter = true
                    }
                    .buttonStyle(.bordered)
                    .disabled(isLoading)
                    
                    Picker("显示模式", selection: $displayMode) {
                        Text("球棍模型").tag(ProteinViewer.DisplayMode.ballAndStick)
                        Text("空间填充").tag(ProteinViewer.DisplayMode.spaceFilling)
                        Text("骨架模型").tag(ProteinViewer.DisplayMode.backbone)
                    }
                    .onChange(of: displayMode) { _, newMode in
                        Task {
                            await proteinViewer.updateDisplayMode(newMode)
                        }
                    }
                    .disabled(!modelLoaded || isLoading)
                    
                    Toggle("显示化学键", isOn: $showBonds)
                        .onChange(of: showBonds) { _, newValue in
                            proteinViewer.toggleBonds()
                        }
                        .disabled(!modelLoaded || isLoading)
                    
                    Button(isMeasuring ? "结束测量" : "开始测量") {
                        isMeasuring.toggle()
                        if !isMeasuring {
                            proteinViewer.clearMeasurement()
                            measurementDistance = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(!modelLoaded || isLoading)
                }
                .padding()
                
                if let distance = measurementDistance {
                    Text(String(format: "原子间距离: %.2f Å", distance))
                        .padding()
                }
                
                if isMeasuring {
                    Text("请点击两个原子进行距离测量")
                        .foregroundColor(.secondary)
                        .padding()
                }
            }
            .padding()
            .glassBackgroundEffect()
            .disabled(isLoading)
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [.init(filenameExtension: "pdb")!],
            allowsMultipleSelection: false
        ) { result in
            Task {
                do {
                    let urls = try result.get()
                    if let url = urls.first {
                        print("选择了文件: \(url.lastPathComponent)")
                        
                        // 设置加载状态
                        isLoading = true
                        
                        // 重置渲染状态
                        modelLoaded = false
                        
                        // 异步加载模型
                        try await proteinViewer.loadPDBFile(from: url, lowQualityMode: lowQualityMode)
                        
                        // 更新UI状态
                        modelLoaded = true
                        isLoading = false
                        showSuccessMessage = true
                        print("模型加载完成")
                    }
                } catch {
                    errorMessage = error.localizedDescription
                    showError = true
                    isLoading = false
                    print("加载文件错误: \(error.localizedDescription)")
                }
            }
        }
        .alert("错误", isPresented: $showError) {
            Button("确定") {
                showError = false
            }
        } message: {
            Text(errorMessage ?? "未知错误")
        }
    }
    
    private func handleTap(entity: ModelEntity) {
        if let index = getAtomIndex(entity) {
            if isMeasuring {
                proteinViewer.addMeasurementPoint(index)
                measurementDistance = proteinViewer.getDistance()
            } else {
                selectedAtomIndex = index
                proteinViewer.selectAtom(at: index)
            }
        }
    }
    
    private func getAtomIndex(_ entity: ModelEntity) -> Int? {
        // 这里需要实现从ModelEntity获取原子索引的逻辑
        // 可以通过遍历proteinViewer的atomEntities来找到对应的索引
        return nil
    }
}

#Preview(windowStyle: .automatic) {
    ContentView()
        .environment(AppModel())
}

