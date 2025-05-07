import SwiftUI
import RealityKit
import Metal
import MetalKit
import Combine
import Foundation
import ModelIO
import simd

@MainActor
class ProteinViewer: ObservableObject {
    // MARK: - Display Mode
    enum DisplayMode {
        case ballAndStick    // 球棍模型
        case spaceFilling    // 空间填充模型
        case proteinRibbon   // 蛋白质飘带模型
        case proteinSurface  // 蛋白质表面模型
    }
    
    // MARK: - Data Types
    struct AtomData {
        let element: String
        let position: SIMD3<Float>
        let index: Int
    }
    
    struct Vertex {
        let position: SIMD3<Float>
        let normal: SIMD3<Float>
        let index: UInt32
    }
    
    // MARK: - Metal & RealityKit Properties
    private var metalDevice: MTLDevice?
    private var metalCommandQueue: MTLCommandQueue?
    // Metal着色器相关属性
    private var metalLibrary: MTLLibrary?
    private var vertexFunction: MTLFunction?
    private var fragmentFunction: MTLFunction?
    private var pipelineState: MTLRenderPipelineState?
    
    private var rootEntity: Entity?
    private var atomsEntity = Entity()
    private var bondsEntity = Entity()
    
    // 状态和数据
    private var atomsData: [AtomData] = []
    private var displayMode: DisplayMode = .ballAndStick
    private var selectedAtoms: Set<Int> = []
    private var showBonds: Bool = true
    private var atomEntityMap: [Int: ModelEntity] = [:] // 映射原子索引到实体
    private var directionalLight: DirectionalLightComponent?
    
    // 测量相关
    private var measurementPoints: [Int] = []
    private var measurementLines: [Entity] = []
    
    // 状态跟踪
    @Published var isLoading: Bool = false
    @Published var loadingProgress: Float = 0.0
    @Published var errorMessage: String? = nil
    
    // MARK: - Constants
    private enum Constants {
        static let atomColors: [String: SIMD4<Float>] = [
            "H": SIMD4<Float>(1.0, 1.0, 1.0, 1.0), // 白色
            "C": SIMD4<Float>(0.8, 0.8, 0.8, 1.0), // 灰色
            "N": SIMD4<Float>(0.0, 0.0, 1.0, 1.0), // 蓝色
            "O": SIMD4<Float>(1.0, 0.0, 0.0, 1.0), // 红色
            "P": SIMD4<Float>(1.0, 0.5, 0.0, 1.0), // 橙色
            "S": SIMD4<Float>(1.0, 1.0, 0.0, 1.0), // 黄色
            "FE": SIMD4<Float>(0.65, 0.35, 0.2, 1.0), // 棕色
            "ZN": SIMD4<Float>(0.5, 0.5, 0.5, 1.0), // 灰色
            "MG": SIMD4<Float>(0.0, 0.8, 0.0, 1.0), // 绿色
            "CA": SIMD4<Float>(1.0, 0.5, 0.8, 1.0), // 粉色
            
            "CL": SIMD4<Float>(0.0, 1.0, 0.0, 1.0), // 氯 - 绿色
            "F": SIMD4<Float>(0.0, 0.8, 0.8, 1.0), // 氟 - 青绿色
            "BR": SIMD4<Float>(0.6, 0.2, 0.2, 1.0), // 溴 - 深红棕
            "I": SIMD4<Float>(0.4, 0.0, 0.8, 1.0), // 碘 - 深紫
            
            "CU": SIMD4<Float>(0.8, 0.5, 0.2, 1.0), // 铜 - 铜橘色
            "MN": SIMD4<Float>(0.6, 0.6, 0.8, 1.0), // 锰 - 蓝灰
            "CO": SIMD4<Float>(1.0, 0.0, 1.0, 1.0), // 钴 - 紫色
            "NI": SIMD4<Float>(0.3, 0.8, 0.8, 1.0), // 镍 - 青蓝色
            
            "NA": SIMD4<Float>(0.2, 0.2, 1.0, 1.0), // 钠 - 蓝紫
            "K": SIMD4<Float>(0.5, 0.1, 1.0, 1.0), // 钾 - 紫色
            
            "B": SIMD4<Float>(1.0, 0.7, 0.7, 1.0), // 硼 - 淡粉红
            "X": SIMD4<Float>(0.8, 0.0, 0.8, 1.0) // 紫红色
        ]
        
        // 增加原子半径，使其更接近真实的van der Waals半径
        static let atomRadii: [String: Float] = [
            "H": 0.030,
            "C": 0.040, 
            "N": 0.038, 
            "O": 0.035, 
            "P": 0.042, 
            "S": 0.043, 
            "FE": 0.045, 
            "ZN": 0.042, 
            "MG": 0.041, 
            "CA": 0.047, 
            
            "CL": 0.044, 
            "F": 0.038,  
            "BR": 0.045, 
            "I": 0.048, 
            
            "CU": 0.045, 
            "MN": 0.043, 
            "CO": 0.035,
            "NI": 0.041, 
            
            "NA": 0.045, 
            "K": 0.050,  
            
            "B": 0.038, 
            "X": 0.040   
        ]
        
        
        static let maxAtoms = 1000
        static let bondRadius: Float = 0.01 // 从0.02增加到0.01，使键更细以确保可见
        static let bondMaxLength: Float = 2.5 // 从2.0增加到2.5，允许更长的化学键
        static let measurementLineRadius: Float = 0.02
        static let bondColor: UIColor = .gray // 使用灰色
    }
    
    // MARK: - Initialization
    init() {
        print("初始化ProteinViewer")
        setupMetal()
        setupScene()
    }
    
    private func setupMetal() {
        // 获取默认Metal设备
        metalDevice = MTLCreateSystemDefaultDevice()
        
        guard let device = metalDevice else {
            print("警告：无法创建Metal设备")
            return
        }
        
        metalCommandQueue = device.makeCommandQueue()
        print("Metal设备初始化成功")
        
        // 加载Metal着色器
        do {
            // 从默认位置加载着色器文件
            metalLibrary = try device.makeDefaultLibrary(bundle: Bundle.main)
            print("Metal库加载成功")
            
            // 获取顶点和片段着色器函数
            if let library = metalLibrary {
                vertexFunction = library.makeFunction(name: "vertexShader")
                fragmentFunction = library.makeFunction(name: "fragmentShader")
                
                if vertexFunction != nil && fragmentFunction != nil {
                    print("着色器函数加载成功")
                    
                    // 创建渲染管线状态
                    let pipelineDescriptor = MTLRenderPipelineDescriptor()
                    pipelineDescriptor.vertexFunction = vertexFunction
                    pipelineDescriptor.fragmentFunction = fragmentFunction
                    
                    // 设置颜色格式
                    pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
                    
                    // 创建顶点描述符
                    let vertexDescriptor = MTLVertexDescriptor()
                    vertexDescriptor.attributes[0].format = .float3
                    vertexDescriptor.attributes[0].offset = 0
                    vertexDescriptor.attributes[0].bufferIndex = 0
                    vertexDescriptor.layouts[0].stride = MemoryLayout<SIMD3<Float>>.stride
                    
                    // 添加纹理坐标属性
                    vertexDescriptor.attributes[1].format = .float2
                    vertexDescriptor.attributes[1].offset = MemoryLayout<SIMD3<Float>>.stride
                    vertexDescriptor.attributes[1].bufferIndex = 0
                    vertexDescriptor.layouts[0].stride = MemoryLayout<SIMD3<Float>>.stride + MemoryLayout<SIMD2<Float>>.stride
                    
                    // 将顶点描述符设置到渲染管线描述符
                    pipelineDescriptor.vertexDescriptor = vertexDescriptor
                    
                    // 创建渲染管线状态
                    do {
                        pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
                        print("渲染管线状态创建成功")
                    } catch {
                        print("创建渲染管线状态失败: \(error.localizedDescription)")
                    }
                } else {
                    print("警告：无法加载着色器函数，请检查函数名称是否正确")
                }
            }
        } catch {
            print("加载Metal库失败: \(error.localizedDescription)")
        }
    }
    
    private func setupScene() {
        // 创建根实体和子实体
        rootEntity = Entity()
        atomsEntity = Entity()
        bondsEntity = Entity()
        bondsEntity.isEnabled = true // 确保键实体默认可见
        
        // 添加简单光照
        let light = Entity()
        var lightComponent = PointLightComponent()
        lightComponent.intensity = 500
        lightComponent.color = .white
        light.components[PointLightComponent.self] = lightComponent
        light.position = [0, 2, 2]
        
        if let rootEntity = rootEntity {
            rootEntity.addChild(light)
            
            // 添加子实体到根实体
            rootEntity.addChild(atomsEntity)
            rootEntity.addChild(bondsEntity)
            print("场景初始化：bondsEntity已添加到rootEntity，isEnabled=\(bondsEntity.isEnabled)")
        }
    }
    
    // MARK: - Public Methods
    func getScene() -> Entity? {
        return rootEntity
    }
    
    // 新增自适应屏幕的重置方法
    @MainActor
    func resetAndAdaptToScreen() async {
        print("重置模型位置并自适应屏幕")
        
        // 如果没有根实体或没有原子数据，直接返回
        guard let rootEntity = rootEntity, !atomsData.isEmpty else {
            print("没有可重置的模型")
            return
        }
        
        // 完全重置状态
        // 重置缩放到1.0
        rootEntity.scale = [1.0, 1.0, 1.0]
        // 重置位置到原点
        rootEntity.position = [0, 0, 0]
        // 重置原子位置
        atomsEntity.position = [0, 0, 0]
        
        // 重置旋转到默认方向
        rootEntity.orientation = simd_quatf(angle: 0, axis: [0, 1, 0])
        
        // 应用自适应调整
        adjustModelForVisibility()
        
        // 发送变更通知
        objectWillChange.send()
        
        print("模型已完全重置并自适应屏幕")
    }
    
    func loadPDBFile(from url: URL, lowQualityMode: Bool = true) async throws {
        // 设置状态
        isLoading = true
        loadingProgress = 0.0
        errorMessage = nil
        objectWillChange.send()
        
        print("开始加载PDB文件: \(url.lastPathComponent), 低质量模式: \(lowQualityMode)")
        
        do {
            // 完全重置根实体的状态
            if let rootEntity = rootEntity {
                rootEntity.scale = [1.0, 1.0, 1.0]  // 重置缩放
                rootEntity.position = [0, 0, 0]     // 重置位置
                if atomsEntity.parent != nil {
                    atomsEntity.position = [0, 0, 0]    // 重置原子位置
                }
            }
            
            // 清理当前模型（这里后续看看要不要删改）
            //clearCurrentModel()
            
            // 解析PDB文件
            let pdbData = try String(contentsOf: url, encoding: .utf8)
            var allAtoms = try parsePDBFile(pdbData)
            print("成功解析PDB文件，获取到\(allAtoms.count)个原子")
            
            // 限制原子数量
            let maxAtoms = Constants.maxAtoms
            if allAtoms.count > maxAtoms {
                let step = allAtoms.count / maxAtoms
                allAtoms = stride(from: 0, to: allAtoms.count, by: step).map { allAtoms[$0] }
                print("限制后原子数量: \(allAtoms.count)")
            }
            
            loadingProgress = 0.3
            objectWillChange.send()
            
            // 预处理数据
            prepareAtomData(from: allAtoms)
            print("准备原子数据完成，总共\(atomsData.count)个原子")
            
            loadingProgress = 0.5
            objectWillChange.send()
            
            // 使用RealityKit创建基础模型
            await createRealityKitModel(lowQualityMode: lowQualityMode)
            print("模型创建完成")
            
            loadingProgress = 0.8
            objectWillChange.send()
            
            // 使用自适应方法调整模型位置和大小，替代简单的居中
            adjustModelForVisibility()
            print("模型已自适应屏幕")
            
            loadingProgress = 1.0
            isLoading = false
            objectWillChange.send()
            print("PDB文件加载完成，通知已发送")
            
        } catch {
            print("处理PDB文件时出错: \(error.localizedDescription)")
            isLoading = false
            errorMessage = "加载失败: \(error.localizedDescription)"
            objectWillChange.send()
            throw error
        }
    }
    
    // MARK: - 数据准备和渲染
    private func prepareAtomData(from pdbAtoms: [PDBAtom]) {
        // 清空现有数据
        atomsData.removeAll()
        
        // 转换为AtomData
        for (index, atom) in pdbAtoms.enumerated() {
            let atomData = AtomData(
                element: atom.element,
                position: [atom.x, atom.y, atom.z],
                index: index
            )
            atomsData.append(atomData)
        }
    }
    
    private func createRealityKitModel(lowQualityMode: Bool) async {
        // 清空当前实体
        atomsEntity.children.removeAll()
        bondsEntity.children.removeAll()
        atomEntityMap.removeAll()
        
        // 定义共享网格资源 - 为了提高性能，只为每种元素创建一个网格
        var meshResources: [String: MeshResource] = [:]
        
        // 创建原子模型
        for (index, atomData) in atomsData.enumerated() {
            let element = atomData.element
            
            // 跳过未知原子（X元素）的显示
            if element == "X" {
                print("跳过未知原子 (X) 的显示，索引: \(index)")
                continue
            }
            
            // 获取或创建该元素的网格资源
            if meshResources[element] == nil {
                var radius: Float = 0.0
                
                // 获取半径
                radius = Constants.atomRadii[element] ?? 0.25  // 使用常量中定义的半径
                
                // 使用较高的细分度来提高球体质量
                let subdivision = lowQualityMode ? 8 : 12  // 增加细分度
                meshResources[element] = .generateSphere(radius: radius)
            }
            
            if let mesh = meshResources[element] {
                // 使用共享网格创建原子实体
                let atomEntity = ModelEntity(mesh: mesh)
                atomEntity.position = atomData.position
                atomEntity.name = "atom_\(index)" // ✅ 添加名称
                atomEntity.generateCollisionShapes(recursive: false)

                
                // 设置材质 - 使用更高质量的材质
                var material = SimpleMaterial()
                
                // 使用常量中的颜色
                var colorRGBA = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0) // 默认紫色
                
                material.color = .init(tint: UIColor(red: CGFloat(colorRGBA.x),
                                                     green: CGFloat(colorRGBA.y),
                                                     blue: CGFloat(colorRGBA.z),
                                                     alpha: CGFloat(colorRGBA.w)))
                
                // 添加适度的材质属性，降低金属感和光滑度
                material.roughness = .init(floatLiteral: 0.5)  // 增加粗糙度
                material.metallic = .init(floatLiteral: 0.05)  // 大幅降低金属感
                
                atomEntity.model?.materials = [material]
                atomsEntity.addChild(atomEntity)
                atomEntityMap[index] = atomEntity
                
                // 每批次处理后暂停一下，避免UI冻结
                if index % 20 == 0 && index > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
                }
            }
        }
        
        // 在球棍模型或蛋白质飘带模型下创建化学键
        if displayMode == .ballAndStick || displayMode == .proteinRibbon {
            // 球棍模型下创建更真实的化学键
            if displayMode == .ballAndStick {
                print("球棍模型：准备创建化学键，总原子数：\(atomsData.count)")
                // 使用新方法创建符合化学原理的键
                await createChemicalBonds()
            }
            // 飘带模型下，仅当原子数量较少时创建键
            else if displayMode == .proteinRibbon && !lowQualityMode && atomsData.count < 100 {
                await createSimpleBonds()
            }
        }
        
        // 在空间填充模型下，优化原子间距离以使其更贴合
        if displayMode == .spaceFilling {
            await optimizeSpaceFillingPositions()
        }
        
        // 在所有模型创建完成后自动调整大小和位置
        adjustModelForVisibility()
    }
    
    // 添加新方法恢复原子的原始位置
    private func restoreOriginalAtomPositions() async {
        // 恢复原子位置到原始数据
        for (index, atomData) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                // 恢复原始位置
                atomEntity.position = atomData.position
                
                // 恢复材质和颜色
                let element = atomData.element
                var material = SimpleMaterial()
                
                // 获取原始颜色
                let colorRGBA = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                
                // 设置基本材质属性
                material.color = .init(tint: UIColor(
                    red: CGFloat(colorRGBA.x),
                    green: CGFloat(colorRGBA.y),
                    blue: CGFloat(colorRGBA.z),
                    alpha: CGFloat(colorRGBA.w)))
                
                material.roughness = .init(floatLiteral: 0.5)  // 标准粗糙度
                material.metallic = .init(floatLiteral: 0.05)  // 低金属感
                
                atomEntity.model?.materials = [material]
                
                // 确保原子可见
                atomEntity.isEnabled = true
                
                // 每批次处理后暂停一下避免UI冻结
                if index % 20 == 0 && index > 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
                }
            }
        }
        
        // 恢复完成后，立即应用合适的缩放和属性
        updateAtomDisplay()
        
        // 居中模型确保视野正确
        centerModel()
    }
    
    // 修改optimizeSpaceFillingPositions方法，改进原子间的紧凑算法，确保空间填充模型中原子之间无间隙
    private func optimizeSpaceFillingPositions() async {
        print("优化空间填充模型原子位置")
        
        // 备份原始位置，以便切换回其他模式时恢复
        var originalPositions: [Int: SIMD3<Float>] = [:]
        for (index, _) in atomsData.enumerated() {
            if let atom = atomEntityMap[index] {
                originalPositions[index] = atom.position
            }
        }
        
        // 使用负值使原子彼此重叠
        let distanceAdjustmentFactor: Float = 0.82
        // 增大原子尺寸
        let atomScaleFactor: Float = 4.0
        
        // 创建临时数据结构用于优化
        var positions: [Int: SIMD3<Float>] = [:]
        var radii: [Int: Float] = [:]
        var adjustedPositions: [Int: SIMD3<Float>] = [:]
        
        // 初始化原子数据
        for (index, atomData) in atomsData.enumerated() {
            guard let atom = atomEntityMap[index] else { continue }
            positions[index] = atom.position
            let element = atomData.element
            
            // 根据元素类型调整半径
            var radiusMultiplier: Float = 1.0
            if element == "H" { radiusMultiplier = 0.9 }    // 氢原子稍小
            else if element == "C" { radiusMultiplier = 1.0 } // 碳原子标准大小
            else if element == "O" { radiusMultiplier = 1.05 } // 氧原子稍大
            else if element == "N" { radiusMultiplier = 1.05 } // 氮原子稍大
            else if element == "S" { radiusMultiplier = 1.1 }  // 硫原子更大
            else if element == "CO" { radiusMultiplier = 0.6 } // 钴原子明显缩小，避免体积超大
            
            radii[index] = (Constants.atomRadii[element] ?? 0.25) * atomScaleFactor * radiusMultiplier
        }
        
        // 创建网格以优化相邻原子搜索
        let gridSize: Float = 1.0
        var grid: [SIMD3<Int>: [Int]] = [:]
        
        // 将原子放入网格
        for (index, position) in positions {
            let gridPos = SIMD3<Int>(
                Int(position.x / gridSize),
                Int(position.y / gridSize),
                Int(position.z / gridSize)
            )
            grid[gridPos, default: []].append(index)
        }
        func getEntityAtomIndex(_ entity: ModelEntity) -> Int? {
            let name = entity.name
            if name.starts(with: "atom_") {
                let indexString = name.replacingOccurrences(of: "atom_", with: "")
                return Int(indexString)
            }
            return nil
        }


        // 获取一个原子邻近的网格位置
        func getNeighborGridPositions(_ position: SIMD3<Float>) -> [SIMD3<Int>] {
            let gridPos = SIMD3<Int>(
                Int(position.x / gridSize),
                Int(position.y / gridSize),
                Int(position.z / gridSize)
            )
            var neighbors: [SIMD3<Int>] = []
            
            // 检查周围27个网格位置
            for dx in -1...1 {
                for dy in -1...1 {
                    for dz in -1...1 {
                        neighbors.append(SIMD3<Int>(gridPos.x + dx, gridPos.y + dy, gridPos.z + dz))
                    }
                }
            }
            return neighbors
        }
        
        // 执行多次迭代，逐步优化位置
        for iteration in 0..<6 {
            // 调整系数随迭代次数变化，后期迭代调整更精细
            let adjustFactor: Float = 1.0 - Float(iteration) * 0.15
            // 增加重叠因子，让分子越来越紧凑
            let overlapFactor: Float = distanceAdjustmentFactor + Float(iteration) * 0.02
            
            // 更新网格
            grid.removeAll()
            for (index, position) in positions {
                let gridPos = SIMD3<Int>(
                    Int(position.x / gridSize),
                    Int(position.y / gridSize),
                    Int(position.z / gridSize)
                )
                grid[gridPos, default: []].append(index)
            }
            
            for i in 0..<atomsData.count {
                guard let atom1Position = positions[i], let radius1 = radii[i] else { continue }
                
                var totalForce = SIMD3<Float>(0, 0, 0)
                var interactionCount = 0
                
                // 获取可能相互作用的邻近原子
                let neighborGridPositions = getNeighborGridPositions(atom1Position)
                var neighborIndices: [Int] = []
                
                for gridPos in neighborGridPositions {
                    if let atoms = grid[gridPos] {
                        neighborIndices.append(contentsOf: atoms)
                    }
                }
                
                // 对每个邻近原子计算力
                for j in neighborIndices where j != i {
                    guard let atom2Position = positions[j], let radius2 = radii[j] else { continue }
                    
                    let distance = length(atom1Position - atom2Position)
                    let idealDistance = (radius1 + radius2) * overlapFactor
                    
                    if distance < 0.01 { // 防止除以零或极小值
                        // 原子完全重合，随机分开
                        let randomDir = normalize(SIMD3<Float>(
                            Float.random(in: -1...1),
                            Float.random(in: -1...1),
                            Float.random(in: -1...1)
                        ))
                        totalForce += randomDir * 0.1
                        interactionCount += 1
                        continue
                    }
                    
                    if distance < idealDistance * 0.98 {
                        // 原子太近，需要推开
                        let direction = normalize(atom1Position - atom2Position)
                        let repulsionStrength = (idealDistance - distance) / idealDistance * 0.8 * adjustFactor
                        totalForce += direction * repulsionStrength * radius1
                        interactionCount += 1
                    } else if distance < idealDistance * 1.02 {
                        // 原子距离正好，不调整
                        continue
                    } else if distance < idealDistance * 3.0 {
                        // 原子太远，需要拉近 (从2.5增加到3.0)
                        let direction = normalize(atom2Position - atom1Position)
                        let attractionStrength = (distance - idealDistance) / idealDistance * 0.4 * adjustFactor
                        totalForce += direction * attractionStrength * radius1
                        interactionCount += 1
                    }
                }
                
                if interactionCount > 0 {
                    let averageForce = totalForce / Float(interactionCount)
                    let newPosition = atom1Position + averageForce
                    adjustedPositions[i] = newPosition
                } else {
                    adjustedPositions[i] = atom1Position
                }
            }
            
            // 更新位置
            for (index, newPosition) in adjustedPositions {
                positions[index] = newPosition
            }
            
            // 更短的暂停时间以提高性能
            if iteration % 2 == 0 {
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }
        
        // 应用最终的优化位置
        for (index, finalPosition) in positions {
            if let atomEntity = atomEntityMap[index] {
                atomEntity.position = finalPosition
                atomEntity.scale = [atomScaleFactor, atomScaleFactor, atomScaleFactor]
            }
        }
        
        // 增强颜色
        enhanceSpaceFillingColors()
    }
    
    private func createSimpleBonds() async {
        let maxAtomsForBonds = atomsData.count
        // 使用非常细的键半径
        let bondRadius: Float = Constants.bondRadius * 0.4 // 使键更加细，从0.6减小到0.4
        let bondThreshold: Float = 2.2 // 从1.8增加到2.2埃，允许检测更长的化学键
        let maxBonds = Constants.maxAtoms * 5 // 增加最大键数量，从2倍增加到5倍
        var bondCount = 0
        
        // 创建一个词典来存储已经连接的原子对，避免重复连接
        var connectedPairs = Set<String>()
        
        print("开始创建化学键，阈值：\(bondThreshold)埃，最大键数：\(maxBonds)")
        
        for i in 0..<maxAtomsForBonds {
            for j in (i+1)..<atomsData.count {
                if bondCount >= maxBonds { break }
                
                // 计算两原子间距离
                let distance = length(atomsData[i].position - atomsData[j].position)
                
                // 创建一个原子对的唯一标识，避免重复连接
                let pairKey = "\(min(i, j))-\(max(i, j))"
                
                // 如果距离小于阈值且尚未连接，则创建键
                if distance <= bondThreshold && !connectedPairs.contains(pairKey) {
                    connectedPairs.insert(pairKey)
                    
                    let start = atomsData[i].position
                    let end = atomsData[j].position
                    let midpoint = (start + end) / 2
                    let direction = normalize(end - start)
                    
                    // 使用圆柱体表示化学键（很细的棒状）
                    let bondEntity = ModelEntity(
                        mesh: .generateCylinder(height: distance, radius: bondRadius),
                        materials: [SimpleMaterial(color: Constants.bondColor, roughness: 0.2, isMetallic: true)]
                    )
                    bondEntity.position = midpoint
                    if abs(direction.y) > 0.99 {
                        bondEntity.orientation = simd_quatf(angle: direction.y > 0 ? 0 : .pi, axis: [1, 0, 0])
                    } else {
                        let rotationAxis = cross(SIMD3<Float>(0, 1, 0), direction)
                        let rotationAngle = acos(direction.y)
                        bondEntity.orientation = simd_quatf(angle: rotationAngle, axis: normalize(rotationAxis))
                    }
                    
                    // 调整材质为稍微带一点金属感
                    if var material = bondEntity.model?.materials.first as? SimpleMaterial {
                        material.metallic = .init(floatLiteral: 0.1) // 添加轻微金属感
                        bondEntity.model?.materials = [material]
                    }
                    
                    bondsEntity.addChild(bondEntity)
                    bondCount += 1
                }
            }
            if bondCount >= maxBonds { break }
            
            // 每处理50个原子暂停一下，避免UI冻结
            if i % 50 == 0 && i > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
            }
        }
        
        print("创建了\(bondCount)个化学键")
    }
    
    private func createChemicalBonds() async {
        // 清空现有键，确保从头创建
        bondsEntity.children.removeAll()
        
        let maxAtomsForBonds = atomsData.count
        // 使用较粗的键半径以确保可见性
        let bondRadius: Float = Constants.bondRadius * 0.8 // 使键粗细适中
        let bondThreshold: Float = 2.2 // 从1.8增加到2.2埃，允许检测更长的化学键
        let maxBonds = Constants.maxAtoms * 5 // 最大键数量
        var bondCount = 0
        
        print("开始创建真实化学键，阈值：\(bondThreshold)埃")
        
        // 跟踪每个原子已经形成的键数量
        var atomBondCounts: [Int: Int] = [:]
        
        // 创建一个词典来存储已经连接的原子对，避免重复连接
        var connectedPairs = Set<String>()
        
        // 获取原子允许的最大键数
        func getMaxBonds(forElement element: String) -> Int {
            switch element.uppercased() {
            case "C": return 4  // 碳原子连四个键
            case "N": return 3  // 氮原子连三个键
            case "O", "S": return 2  // 氧原子和硫原子连两个键
            case "H": return 1  // 氢原子连一个键
            default: return 2   // 其他元素默认连两个键
            }
        }
        
        // 首先为所有原子预设键数量为0
        for i in 0..<atomsData.count {
            atomBondCounts[i] = 0
        }
        
        // 按照距离排序所有可能的原子对，优先处理距离较短的原子对
        struct AtomPair {
            let atom1Index: Int
            let atom2Index: Int
            let distance: Float
        }
        
        var potentialBonds: [AtomPair] = []
        
        // 找出所有可能的原子对
        for i in 0..<maxAtomsForBonds {
            // 跳过未知原子（X元素）
            if atomsData[i].element == "X" {
                continue
            }
            
            // 确保原子实体存在
            guard let atom1 = atomEntityMap[i] else { continue }
            
            for j in (i+1)..<atomsData.count {
                // 同样跳过未知原子
                if atomsData[j].element == "X" {
                    continue
                }
                
                // 确保第二个原子实体存在
                guard let atom2 = atomEntityMap[j] else { continue }
                
                // 使用实体的当前位置计算距离，确保与视图一致
                let distance = length(atom1.position - atom2.position)
                if distance <= bondThreshold {
                    potentialBonds.append(AtomPair(atom1Index: i, atom2Index: j, distance: distance))
                }
            }
        }
        
        // 按距离排序（从短到长）
        potentialBonds.sort { $0.distance < $1.distance }
        
        // 创建键
        for pair in potentialBonds {
            let i = pair.atom1Index
            let j = pair.atom2Index
            
            if bondCount >= maxBonds { break }
            
            // 获取原子元素
            let element1 = atomsData[i].element
            let element2 = atomsData[j].element
            
            // 获取原子已有的键数
            let bondCount1 = atomBondCounts[i] ?? 0
            let bondCount2 = atomBondCounts[j] ?? 0
            
            // 检查原子是否已达到最大键数
            let maxBonds1 = getMaxBonds(forElement: element1)
            let maxBonds2 = getMaxBonds(forElement: element2)
            
            if bondCount1 >= maxBonds1 || bondCount2 >= maxBonds2 {
                continue // 如果任一原子已达到最大键数，则跳过
            }
            
            // 创建一个原子对的唯一标识，避免重复连接
            let pairKey = "\(min(i, j))-\(max(i, j))"
            
            // 如果尚未连接，则创建键
            if !connectedPairs.contains(pairKey) {
                connectedPairs.insert(pairKey)
                
                guard let atom1 = atomEntityMap[i], let atom2 = atomEntityMap[j] else { continue }
                
                let start = atom1.position
                let end = atom2.position
                let midpoint = (start + end) / 2
                let direction = normalize(end - start)
                let distance = length(end - start)
                
                // 使用圆柱体表示化学键
                let bondEntity = ModelEntity(
                    mesh: .generateCylinder(height: distance, radius: bondRadius),
                    materials: [SimpleMaterial(color: Constants.bondColor, roughness: 0.2, isMetallic: true)]
                )
                bondEntity.position = midpoint
                if abs(direction.y) > 0.99 {
                    bondEntity.orientation = simd_quatf(angle: direction.y > 0 ? 0 : .pi, axis: [1, 0, 0])
                } else {
                    let rotationAxis = cross(SIMD3<Float>(0, 1, 0), direction)
                    let rotationAngle = acos(direction.y)
                    bondEntity.orientation = simd_quatf(angle: rotationAngle, axis: normalize(rotationAxis))
                }
                
                // 调整材质为稍微带一点金属感
                if var material = bondEntity.model?.materials.first as? SimpleMaterial {
                    material.metallic = .init(floatLiteral: 0.1) // 添加轻微金属感
                    bondEntity.model?.materials = [material]
                }
                
                bondsEntity.addChild(bondEntity)
                bondCount += 1
                
                // 更新原子的键数
                atomBondCounts[i] = bondCount1 + 1
                atomBondCounts[j] = bondCount2 + 1
            }
            
            // 每处理50个键暂停一下，避免UI冻结
            if bondCount % 50 == 0 && bondCount > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
            }
        }
        
        print("创建了\(bondCount)个化学键")
    }
    
    // 创建长距离化学键的帮助方法
    private func createLongRangeBonds() async {
        // 仅在球棍模型下启用
        guard displayMode == .ballAndStick else { return }
        
        // 清理现有键，重新创建
        bondsEntity.children.removeAll()
        
        let maxAtomsForBonds = atomsData.count
        let bondRadius: Float = Constants.bondRadius  // 使用标准半径
        
        // 使用更大的阈值捕获长距离键
        let longRangeBondThreshold: Float = 3.0  // 非常长的阈值
        let maxBonds = Constants.maxAtoms * 5
        var bondCount = 0
        
        // 创建一个词典来存储已经连接的原子对
        var connectedPairs = Set<String>()
        
        print("检测长距离化学键，阈值：\(longRangeBondThreshold)埃")
        
        // 为每种特定元素对创建专门的键
        // 检查特定类型的原子对
        for i in 0..<maxAtomsForBonds {
            let element1 = atomsData[i].element.uppercased()
            
            for j in (i+1)..<atomsData.count {
                if bondCount >= maxBonds { break }
                
                let element2 = atomsData[j].element.uppercased()
                let pairKey = "\(min(i, j))-\(max(i, j))"
                
                // 已连接的原子对跳过
                if connectedPairs.contains(pairKey) { continue }
                
                // 计算两原子间距离
                let distance = length(atomsData[i].position - atomsData[j].position)
                
                // 判断特定元素对是否应该形成键
                var shouldConnect = false
                
                // 氢键：氧-氢，氮-氢等
                if (element1 == "O" && element2 == "H" || element1 == "H" && element2 == "O") && distance <= 2.0 {
                    shouldConnect = true
                }
                // 氮-氢键
                else if (element1 == "N" && element2 == "H" || element1 == "H" && element2 == "N") && distance <= 2.0 {
                    shouldConnect = true
                }
                // 碳-碳键
                else if element1 == "C" && element2 == "C" && distance <= 1.8 {
                    shouldConnect = true
                }
                // 碳-氧键
                else if (element1 == "C" && element2 == "O" || element1 == "O" && element2 == "C") && distance <= 1.8 {
                    shouldConnect = true
                }
                // 碳-氮键
                else if (element1 == "C" && element2 == "N" || element1 == "N" && element2 == "C") && distance <= 1.8 {
                    shouldConnect = true
                }
                // 碳-硫键
                else if (element1 == "C" && element2 == "S" || element1 == "S" && element2 == "C") && distance <= 2.0 {
                    shouldConnect = true
                }
                // 其他常见键
                else if distance <= 1.5 { // 适用于常见共价键
                    shouldConnect = true
                }
                
                if shouldConnect {
                    connectedPairs.insert(pairKey)
                    
                    let start = atomsData[i].position
                    let end = atomsData[j].position
                    let midpoint = (start + end) / 2
                    let direction = normalize(end - start)
                    
                    // 创建键
                    let bondEntity = ModelEntity(
                        mesh: .generateCylinder(height: distance, radius: bondRadius),
                        materials: [SimpleMaterial(color: Constants.bondColor, roughness: 0.2, isMetallic: true)]
                    )
                    bondEntity.position = midpoint
                    
                    // 设置旋转
                    if abs(direction.y) > 0.99 {
                        bondEntity.orientation = simd_quatf(angle: direction.y > 0 ? 0 : .pi, axis: [1, 0, 0])
                    } else {
                        let rotationAxis = cross(SIMD3<Float>(0, 1, 0), direction)
                        let rotationAngle = acos(direction.y)
                        bondEntity.orientation = simd_quatf(angle: rotationAngle, axis: normalize(rotationAxis))
                    }
                    
                    bondsEntity.addChild(bondEntity)
                    bondCount += 1
                }
            }
        }
        
        print("创建了\(bondCount)个自定义化学键")
    }
    
    // MARK: - Display Mode Control
    func updateDisplayMode(_ mode: DisplayMode) async {
        let previousMode = displayMode
        displayMode = mode

        print("显示模式从\(previousMode)切换到\(mode)")

        // 先重置缩放，避免累积放大或缩小
        if let rootEntity = rootEntity {
            rootEntity.scale = [1.0, 1.0, 1.0]
            print("切换显示模式，重置rootEntity缩放")
        }

        // 如果从空间填充切换到其他模式，需要恢复原子原始位置
        if previousMode == .spaceFilling && (mode == .ballAndStick || mode == .proteinRibbon || mode == .proteinSurface) {
            print("从空间填充切换，恢复原子位置和材质")
            await restoreOriginalAtomPositions()
        }

        // 清除模式专属的子实体（比如球棍、飘带模型遗留的）
        clearDisplayModeSpecificEntities()

        // 保存已选中原子列表，以便在显示模式更新后恢复
        let savedSelectedAtoms = selectedAtoms

        // 针对不同显示模式，分别处理
        switch displayMode {
        case .spaceFilling:
            print("应用空间填充优化")
            await optimizeSpaceFillingPositions()
            adjustModelForVisibility()

        case .ballAndStick:
            print("创建球棍模型")
            bondsEntity.children.removeAll()
            bondsEntity.isEnabled = true
            await createChemicalBonds()

            // 若初次检测的键太少，再进行长距离检测
            if bondsEntity.children.count < atomsData.count / 2 {
                print("键数量较少，进行长距离键检测")
                await createLongRangeBonds()
            }

            showBonds = true
            bondsEntity.isEnabled = true

            // 更新原子显示
            updateAtomDisplay()

            adjustModelForVisibility()

        case .proteinRibbon:
            print("创建飘带模型")
            // 隐藏所有原子
            for (_, atomEntity) in atomEntityMap {
                atomEntity.isEnabled = false
            }

            // 创建飘带
            await createProteinRibbon()

            showBonds = false
            bondsEntity.isEnabled = false

            adjustModelForVisibility()

        case .proteinSurface:
            print("创建表面模型")
            
            // 隐藏所有原子，表面模型使用独立的实体显示
            for (_, atomEntity) in atomEntityMap {
                atomEntity.isEnabled = false
            }
            
            // 创建分子表面
            await createProteinSurface()
            
            // 表面模式下隐藏化学键
            showBonds = false
            bondsEntity.isEnabled = false
            
            adjustModelForVisibility()
        }

        // 更新原子样式（如需要）
        updateAtomDisplay()

        // 恢复选中原子的状态
        print("恢复\(savedSelectedAtoms.count)个已选中原子的状态")
        for index in savedSelectedAtoms {
            if let atomEntity = atomEntityMap[index] {
                // 确保原子在selectedAtoms集合中
                selectedAtoms.insert(index)
                
                // 应用选中材质
                let selectedMaterial = SimpleMaterial(
                    color: .green,
                    roughness: 0.1,
                    isMetallic: true
                )
                
                if let modelMesh = atomEntity.model?.mesh {
                    atomEntity.model = ModelComponent(mesh: modelMesh, materials: [selectedMaterial])
                    print("恢复原子\(index)的选中状态")
                    
                    // 如果在飘带模式，确保选中的原子可见
                    if displayMode == .proteinRibbon {
                        atomEntity.isEnabled = true
                        // 增加选中原子的大小以增强视觉效果
                        atomEntity.scale = [1.5, 1.5, 1.5]
                    }
                }
            }
        }

        // 深度着色仅在空间填充模式下使用
        if displayMode == .spaceFilling {
            applySimplifiedDepthShading()
            
            // 在深度着色后，再次确保选中原子保持绿色
            for index in selectedAtoms {
                if let atomEntity = atomEntityMap[index] {
                    let selectedMaterial = SimpleMaterial(
                        color: .green,
                        roughness: 0.1,
                        isMetallic: true
                    )
                    
                    if let modelMesh = atomEntity.model?.mesh {
                        atomEntity.model = ModelComponent(mesh: modelMesh, materials: [selectedMaterial])
                    }
                }
            }
        }

        // 最后通知UI刷新
        objectWillChange.send()
    }

    
    private func updateAtomDisplay() {
        // 在飘带模型和表面模型中隐藏所有原子
        if displayMode == .proteinRibbon || displayMode == .proteinSurface {
            for (_, atomEntity) in atomEntityMap {
                atomEntity.isEnabled = false
            }
            // 对于选中的原子，如果在飘带模式下，保持可见
            if displayMode == .proteinRibbon {
                for index in selectedAtoms {
                    if let atomEntity = atomEntityMap[index] {
                        atomEntity.isEnabled = true
                        atomEntity.scale = [1.5, 1.5, 1.5] // 增大选中原子的尺寸
                    }
                }
            }
            return
        }
        
        // 更新原子显示根据不同模式
        for (index, atomData) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                // 确保原子可见（除了飘带模型和表面模型）
                atomEntity.isEnabled = true
                
                let element = atomData.element
                let baseRadius = Constants.atomRadii[element] ?? 0.25
                
                var scaleFactor: Float = 1.0
                var radiusMultiplier: Float = 1.0
                
                switch displayMode {
                case .ballAndStick:
                    scaleFactor = 2.0 // 从1.2增加到2.0，使球体更大，与标准球棍模型比例更加相符
                    radiusMultiplier = 1.0
                    
                    // 关键修改：确保不覆盖已选中原子的颜色
                    if !selectedAtoms.contains(index) {
                        let element = atomData.element
                        let color = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)

                        let material = SimpleMaterial(
                            color: UIColor(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: CGFloat(color.w)),
                            roughness: 0.3,
                            isMetallic: false
                        )

                        // 强制替换材质，确保刷新生效
                        if let model = atomEntity.model {
                            atomEntity.model = ModelComponent(mesh: model.mesh, materials: [material])
                        }
                    } else {
                        // 对于已选中的原子，确保它们保持绿色
                        print("保持原子\(index)的选中状态（绿色）")
                    }

                case .spaceFilling:
                    // 空间填充模型不在这里设置scale，交由optimizeSpaceFillingPositions处理
                    // 不做任何操作，让优化函数处理
                    continue
                
                case .proteinRibbon, .proteinSurface:
                    // 在飘带模型和表面模型中，已经在前面处理了
                    continue
                }
                
                // 应用缩放，但不改变已选中原子的大小
                if !selectedAtoms.contains(index) {
                    atomEntity.scale = [scaleFactor, scaleFactor, scaleFactor]
                } else {
                    // 选中原子使用更大的尺寸
                    atomEntity.scale = [scaleFactor * 1.2, scaleFactor * 1.2, scaleFactor * 1.2]
                }
                
                // 为空间填充模型应用更加紧凑的材质
                if displayMode == .spaceFilling && !selectedAtoms.contains(index) {
                    // 优化材质
                    let element = atomData.element
                    
                    // 创建新材质
                    var material = SimpleMaterial()
                    
                    // 使用基础颜色，不再依赖atomDistances
                    let baseColor = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                    
                    // 设置材质属性
                    material.roughness = .init(floatLiteral: 0.3) // 中等粗糙度
                    material.metallic = .init(floatLiteral: 0.1) // 低金属感
                    material.color = .init(tint: UIColor(red: CGFloat(baseColor.x),
                                                  green: CGFloat(baseColor.y),
                                                  blue: CGFloat(baseColor.z),
                                                  alpha: CGFloat(baseColor.w)))
                    
                    atomEntity.model?.materials = [material]
                }
            }
        }
        
        // 重新应用选中原子的颜色，确保它们不会被覆盖
        for index in selectedAtoms {
            if let atomEntity = atomEntityMap[index] {
                // 使用更鲜艳的绿色和更明显的材质效果
                let selectedMaterial = SimpleMaterial(
                    color: .green,
                    roughness: 0.1,
                    isMetallic: true
                )
                
                if let modelMesh = atomEntity.model?.mesh {
                    atomEntity.model = ModelComponent(mesh: modelMesh, materials: [selectedMaterial])
                    print("重新应用原子\(index)的绿色选中效果")
                }
            }
        }
        
        // 键的显示由模式控制
        bondsEntity.isEnabled = (displayMode == .ballAndStick && showBonds) || (displayMode == .proteinRibbon && showBonds)
        
        // 如果是空间填充模型，应用简化的深度着色
        if displayMode == .spaceFilling {
            applySimplifiedDepthShading()
        }
    }
    
    // 简化的深度着色方法，保持原子颜色不变但调整亮度
    private func applySimplifiedDepthShading() {
        // 找出所有原子的深度范围
        guard !atomsData.isEmpty else { return }
        
        // 计算相机位置
        let cameraPosition = SIMD3<Float>(0, 0, 10)
        
        // 计算每个原子到相机的距离
        var atomDistances: [(index: Int, distance: Float)] = []
        
        for (index, _) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                let distance = length(atomEntity.position - cameraPosition)
                atomDistances.append((index: index, distance: distance))
            }
        }
        
        // 按距离排序
        atomDistances.sort { $0.distance < $1.distance }
        
        // 计算最近和最远距离
        guard let minDistance = atomDistances.first?.distance,
              let maxDistance = atomDistances.last?.distance else {
            return
        }
        
        let distanceRange = maxDistance - minDistance
        
        // 为每个原子基于深度应用简单的亮度调整
        for (index, distance) in atomDistances {
            if let atomEntity = atomEntityMap[index],
               var material = atomEntity.model?.materials.first as? SimpleMaterial {
                
                // 计算深度因子(0-1)，0表示最近，1表示最远
                let depthFactor = (distance - minDistance) / max(distanceRange, 0.001)
                
                // 仅轻微调整亮度，不改变色调
                let element = atomsData[index].element
                // 获取原始颜色
                var originalColor: SIMD4<Float>
                
                switch element {
                case "C":
                    // 保持碳原子的灰色
                    originalColor = SIMD4<Float>(0.8, 0.8, 0.8, 1.0)
                case "H":
                    originalColor = SIMD4<Float>(0.9, 0.9, 0.9, 1.0)
                case "O":
                    originalColor = SIMD4<Float>(1.0, 0.0, 0.0, 1.0)
                case "N":
                    originalColor = SIMD4<Float>(0.0, 0.0, 1.0, 1.0)
                case "S":
                    originalColor = SIMD4<Float>(1.0, 0.8, 0.0, 1.0)
                case "P":
                    originalColor = SIMD4<Float>(1.0, 0.5, 0.0, 1.0)
                default:
                    originalColor = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                }
                
                // 轻微减少远处原子的亮度
                let brightnessAdjustment = 1.0 - depthFactor * 0.25
                
                let finalColor = SIMD4<Float>(
                    originalColor.x * brightnessAdjustment,
                    originalColor.y * brightnessAdjustment,
                    originalColor.z * brightnessAdjustment,
                    1.0  // 保持完全不透明
                )
                
                material.color = .init(tint: UIColor(
                    red: CGFloat(finalColor.x),
                    green: CGFloat(finalColor.y),
                    blue: CGFloat(finalColor.z),
                    alpha: CGFloat(finalColor.w)))
                
                atomEntity.model?.materials = [material]
            }
        }
    }
    
    // MARK: - 以下是ContentView需要的方法
    
    // 切换键的显示
    func toggleBonds() {
        // 在飘带模型下，不允许显示键
        if displayMode == .proteinRibbon {
            showBonds = false
            bondsEntity.isEnabled = false
            print("飘带模型：已禁用键显示")
            objectWillChange.send()
            return
        }
        
        showBonds.toggle()
        
        // 在球棍模型下，不允许隐藏键
        if displayMode == .ballAndStick {
            showBonds = true
            bondsEntity.isEnabled = true
            print("球棍模型：键显示已强制启用")
        } else {
            bondsEntity.isEnabled = showBonds && (displayMode == .proteinRibbon)
        }
        
        objectWillChange.send()
    }
    
    // 测量相关函数
    func addMeasurementPoint(_ atomIndex: Int) {
        print("添加测量点: \(atomIndex)，当前已有点数: \(measurementPoints.count)")
        
        if measurementPoints.count >= 2 {
            clearMeasurement()
        }
        
        measurementPoints.append(atomIndex)
        
        if measurementPoints.count == 2 {
            createMeasurementLine()
        }
        
        // 确保原子可见并应用特殊颜色，但不改变大小
        if let atomEntity = atomEntityMap[atomIndex] {
            atomEntity.isEnabled = true
            
            // 应用特殊材质，以区分普通原子
            var material = SimpleMaterial()
            material.color = .init(tint: .init(red: 0.0, green: 0.8, blue: 1.0, alpha: 1.0)) // 亮蓝
            material.roughness = .init(floatLiteral: 0.2)
            material.metallic = .init(floatLiteral: 0.3)

            
            if let modelMesh = atomEntity.model?.mesh {
                // 保留原始大小，只改变材质
                atomEntity.model = ModelComponent(mesh: modelMesh, materials: [material])
            }
            
            print("应用测量点颜色效果到原子\(atomIndex)，保持原始大小")
        }
        
        print("测量点添加完成，当前点数: \(measurementPoints.count)")
        objectWillChange.send()
    }
    
    func clearMeasurement() {
        // 恢复所有测量点原子的原始颜色
        for index in measurementPoints {
            if let atomEntity = atomEntityMap[index] {
                // 恢复原始颜色
                let element = atomsData[index].element
                let colorRGBA = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                
                let originalMaterial = SimpleMaterial(
                    color: UIColor(red: CGFloat(colorRGBA.x),
                                  green: CGFloat(colorRGBA.y),
                                  blue: CGFloat(colorRGBA.z),
                                  alpha: CGFloat(colorRGBA.w)),
                    roughness: 0.3,
                    isMetallic: false
                )
                
                if let modelMesh = atomEntity.model?.mesh {
                    atomEntity.model = ModelComponent(mesh: modelMesh, materials: [originalMaterial])
                }
                
                print("已恢复原子\(index)的原始颜色")
            }
        }
        
        // 移除测量点列表和测量线
        measurementPoints.removeAll()
        for line in measurementLines {
            line.removeFromParent()
        }
        measurementLines.removeAll()
        objectWillChange.send()
    }
    
    func getDistance() -> Float? {
        guard measurementPoints.count == 2,
              let atom1 = atomEntityMap[measurementPoints[0]],
              let atom2 = atomEntityMap[measurementPoints[1]] else {
            return nil
        }
        
        return length(atom1.position - atom2.position)
    }
    
    private func createMeasurementLine() {
        guard measurementPoints.count == 2,
              let atom1 = atomEntityMap[measurementPoints[0]],
              let atom2 = atomEntityMap[measurementPoints[1]] else {
            return
        }
        
        let start = atom1.position
        let end = atom2.position
        let midpoint = (start + end) / 2
        let direction = normalize(end - start)
        let distance = length(end - start)
        
        // 创建一个简单的线条
        let lineRadius = Constants.measurementLineRadius
        let line = ModelEntity(mesh: .generateCylinder(height: distance, radius: lineRadius))
        line.position = midpoint
        
        // 设置旋转
        if abs(direction.y) > 0.99 {
            line.orientation = simd_quatf(angle: direction.y > 0 ? 0 : .pi, axis: [1, 0, 0])
        } else {
            let rotationAxis = cross(SIMD3<Float>(0, 1, 0), direction)
            let rotationAngle = acos(direction.y)
            line.orientation = simd_quatf(angle: rotationAngle, axis: normalize(rotationAxis))
        }
        
        // 设置橙色材质，与测量点颜色一致
        var material = SimpleMaterial()
        material.color = .init(tint: .orange)
        material.roughness = .init(floatLiteral: 0.2)
        material.metallic = .init(floatLiteral: 0.3)
        line.model?.materials = [material]
        
        measurementLines.append(line)
        rootEntity?.addChild(line)
        
        print("创建测量线，连接原子 \(measurementPoints[0]) 和 \(measurementPoints[1])，距离: \(distance)")
    }
    
    // 原子选择相关函数
    func selectAtom(at index: Int) {
        guard let atomEntity = atomEntityMap[index] else { 
            print("selectAtom: 未找到索引为\(index)的原子实体")
            return 
        }

        print("selectAtom: 处理索引为\(index)的原子选择")

        if selectedAtoms.contains(index) {
            // 取消选中：恢复原始颜色
            selectedAtoms.remove(index)
            print("取消选择原子\(index)")

            let element = atomsData[index].element
            let color = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
            let originalMaterial = SimpleMaterial(
                color: UIColor(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: CGFloat(color.w)),
                roughness: 0.3,
                isMetallic: false
            )

            if let modelMesh = atomEntity.model?.mesh {
                atomEntity.model = ModelComponent(mesh: modelMesh, materials: [originalMaterial])
                print("已恢复原子\(index)的原始颜色")
            } else {
                print("错误：无法获取原子\(index)的网格数据")
            }
        } else {
            // 选中：变为绿色
            selectedAtoms.insert(index)
            print("选择原子\(index)")

            // 使用更鲜艳的绿色和更明显的材质效果
            let selectedMaterial = SimpleMaterial(
                color: .orange,
                roughness: 0.1,
                isMetallic: true
            )

            if let modelMesh = atomEntity.model?.mesh {
                atomEntity.model = ModelComponent(mesh: modelMesh, materials: [selectedMaterial])
                print("已将原子\(index)的颜色更改为绿色")
            } else {
                print("错误：无法获取原子\(index)的网格数据")
            }
        }
        
        // 立即更新原子显示
        updateSelectedAtomVisually(at: index)

        // 强制更新UI
        DispatchQueue.main.async {
            self.objectWillChange.send()
        }
    }

    // 新增方法：立即更新选中原子的视觉效果
    private func updateSelectedAtomVisually(at index: Int) {
        guard let atomEntity = atomEntityMap[index] else { return }
        
        // 确保原子可见
        atomEntity.isEnabled = true
        
        // 只更改颜色，不改变大小
        if selectedAtoms.contains(index) {
            // 使用更鲜艳的绿色和更明显的材质效果
            let selectedMaterial = SimpleMaterial(
                color: .green,
                roughness: 0.1,
                isMetallic: true
            )

            if let modelMesh = atomEntity.model?.mesh {
                atomEntity.model = ModelComponent(mesh: modelMesh, materials: [selectedMaterial])
                print("已更新原子\(index)的选中颜色为绿色（保持原始大小）")
            }
        } else {
            // 恢复原始颜色
            let element = atomsData[index].element
            let color = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
            let originalMaterial = SimpleMaterial(
                color: UIColor(red: CGFloat(color.x), green: CGFloat(color.y), blue: CGFloat(color.z), alpha: CGFloat(color.w)),
                roughness: 0.3,
                isMetallic: false
            )

            if let modelMesh = atomEntity.model?.mesh {
                atomEntity.model = ModelComponent(mesh: modelMesh, materials: [originalMaterial])
                print("已恢复原子\(index)的原始颜色（保持原始大小）")
            }
        }
    }
    
    private func updateAtomSelection() {
        for (index, atomData) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                let element = atomData.element
                if let modelComponent = atomEntity.model {
                    var material = modelComponent.materials.first as? SimpleMaterial ?? SimpleMaterial()
                    
                    if selectedAtoms.contains(index) {
                        // 选中的原子显示为黄色
                        material.color = .init(tint: .yellow)
                    } else {
                        // 恢复原来的颜色
                        let colorRGBA = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                        material.color = .init(tint: UIColor(red: CGFloat(colorRGBA.x),
                                                             green: CGFloat(colorRGBA.y),
                                                             blue: CGFloat(colorRGBA.z),
                                                             alpha: CGFloat(colorRGBA.w)))
                    }
                    
                    atomEntity.model?.materials = [material]
                }
            }
        }
    }
    
    // MARK: - Helper Methods
    private func centerModel() {
        guard !atomsData.isEmpty else { return }
        
        var minBounds = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var maxBounds = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)
        
        for atom in atomsData {
            let position = atom.position
            minBounds = min(minBounds, position)
            maxBounds = max(maxBounds, position)
        }
        
        let center = (minBounds + maxBounds) * 0.5
        let size = maxBounds - minBounds
        let maxExtent = max(size.x, size.y, size.z)
        
        // ✅ 让模型默认尺寸适应 RealityView 空间
        let idealModelSize: Float = 0.6 // 适应窗口默认大小
        let scaleFactor = idealModelSize / maxExtent
        
        atomsEntity.position = -center * scaleFactor
        atomsEntity.scale = SIMD3<Float>(repeating: scaleFactor)
        
        bondsEntity.position = -center * scaleFactor
        bondsEntity.scale = SIMD3<Float>(repeating: scaleFactor)
    }
    
    private func clearCurrentModel() {
        atomsEntity.children.removeAll()
        bondsEntity.children.removeAll()
        atomsData.removeAll()
        selectedAtoms.removeAll()
        atomEntityMap.removeAll()
        clearMeasurement()
    }
    
    // MARK: - Data Types
    struct PDBAtom {
        let element: String
        let x: Float
        let y: Float
        let z: Float
        let atomName: String     // 原子名称（如CA、N、C、O等）
        let residueName: String  // 残基名称（如ALA、GLY等）
        let residueNumber: Int   // 残基编号
        let chainID: String      // 链ID
    }
    
    // 存储PDB原子信息的数组，与atomsData一一对应
    private var pdbAtomsData: [PDBAtom] = []
    
    // MARK: - File Parsing
    private func parsePDBFile(_ pdbData: String) throws -> [PDBAtom] {
        var atoms: [PDBAtom] = []
        var elementCounts: [String: Int] = [:] // 用于记录每种元素的原子数量
        var oxygenTypes: [String: Int] = [:] // 专门跟踪不同类型的氧原子
        var unknownElementCount = 0 // 跟踪未知元素(X)的数量
        
        // 用于检测氧原子坐标重复
        var oxygenCoordinates: [(Float, Float, Float)] = []
        var duplicateOxygenCount = 0
        
        // 用于收集残基信息
        var residueSet = Set<String>() // 存储唯一的残基名称
        var residueCountMap: [String: Int] = [:] // 存储每种残基的数量
        var chainResidues: [String: Set<Int>] = [:] // 存储每个链的残基编号，用于计算每条链的残基数量
        
        let lines = pdbData.components(separatedBy: .newlines)
        print("PDB文件共有\(lines.count)行")
        
        for line in lines {
            if line.hasPrefix("ATOM") || line.hasPrefix("HETATM") {
                if line.count >= 54 {
                    // 严格按照PDB标准格式解析
                    // 元素符号在第77-78列
                    let elementField: String
                    if line.count >= 78 {
                        elementField = String(line[76...77]).trimmingCharacters(in: .whitespaces)
                    } else {
                        elementField = ""
                    }
                    
                    // 原子名称在第13-16列
                    let nameField: String
                    if line.count >= 16 {
                        nameField = String(line[12...15]).trimmingCharacters(in: .whitespaces)
                    } else {
                        nameField = ""
                    }
                    
                    // 残基名称在第18-20列
                    let residueName: String
                    if line.count >= 20 {
                        residueName = String(line[17...19]).trimmingCharacters(in: .whitespaces)
                    } else {
                        residueName = "UNK"
                    }
                    
                    // 链ID在第22列
                    let chainID: String
                    if line.count >= 22 {
                        chainID = String(line[21...21])
                    } else {
                        chainID = "A"
                    }
                    
                    // 残基编号在第23-26列
                    let residueNumber: Int
                    if line.count >= 26 {
                        let residueNumberStr = String(line[22...25]).trimmingCharacters(in: .whitespaces)
                        residueNumber = Int(residueNumberStr) ?? 0
                    } else {
                        residueNumber = 0
                    }
                    
                    // 收集残基信息
                    residueSet.insert(residueName)
                    residueCountMap[residueName, default: 0] += 1
                    
                    // 收集每条链的残基编号
                    if chainResidues[chainID] == nil {
                        chainResidues[chainID] = []
                    }
                    chainResidues[chainID]?.insert(residueNumber)
                    
                    // 确定元素
                    var element = ""
                    
                    // 首先使用元素字段
                    if !elementField.isEmpty {
                        element = elementField
                    }
                    // 如果元素字段为空，从原子名称推断
                    else if !nameField.isEmpty {
                        // 对于标准氨基酸原子，第一个字符通常是元素符号
                        let firstChar = String(nameField.prefix(1))
                        
                        // 跟踪调试氧原子类型
                        if nameField.hasPrefix("O") {
                            oxygenTypes[nameField, default: 0] += 1
                            element = "O" // 只使用O作为氧的元素标识
                        }
                        // 对于氢原子，名称可能以H开头或有特殊格式
                        else if nameField.hasPrefix("H") || nameField.contains("H") {
                            element = "H"
                        }
                        // 对于碳原子
                        else if nameField.hasPrefix("C") {
                            element = "C"
                        }
                        // 对于氮原子
                        else if nameField.hasPrefix("N") {
                            element = "N"
                        }
                        // 对于硫原子
                        else if nameField.hasPrefix("S") {
                            element = "S"
                        }
                        // 对于磷原子
                        else if nameField.hasPrefix("P") {
                            element = "P"
                        }
                        // 对于其它可能的双字母元素（如FE, ZN等）
                        else if nameField.count >= 2 {
                            // 提取前两个字母并检查是否是有效元素
                            let possibleElement = String(nameField.prefix(2))
                            if Constants.atomColors[possibleElement.uppercased()] != nil {
                                element = possibleElement
                            } else {
                                // 如果不是已知元素，使用第一个字符
                                element = firstChar
                            }
                        } else {
                            element = firstChar
                        }
                    }
                    
                    // 确保元素名不为空
                    guard !element.isEmpty else {
                        print("忽略无元素信息的原子: \(nameField)")
                        continue
                    }
                    
                    // 如果是未知元素，标记为X但保留在数据中以供参考
                    if Constants.atomColors[element.uppercased()] == nil {
                        print("检测到未知元素: \(element)，设置为X")
                        element = "X"
                        unknownElementCount += 1
                    }
                    
                    // 标准化元素名（首字母大写）
                    element = element.capitalized
                    
                    // 解析坐标
                    if let x = Float(line[30...38].trimmingCharacters(in: .whitespaces)),
                       let y = Float(line[38...46].trimmingCharacters(in: .whitespaces)),
                       let z = Float(line[46...54].trimmingCharacters(in: .whitespaces)) {
                        
                        // 检查氧原子的坐标是否重复
                        if element == "O" {
                            let coord = (x, y, z)
                            if oxygenCoordinates.contains(where: {
                                abs($0.0 - coord.0) < 0.001 &&
                                abs($0.1 - coord.1) < 0.001 &&
                                abs($0.2 - coord.2) < 0.001
                            }) {
                                duplicateOxygenCount += 1
                                continue // 跳过重复的氧原子
                            } else {
                                oxygenCoordinates.append(coord)
                            }
                        }
                        
                        let atom = PDBAtom(
                            element: element, 
                            x: x / 10, 
                            y: y / 10, 
                            z: z / 10,
                            atomName: nameField,
                            residueName: residueName,
                            residueNumber: residueNumber,
                            chainID: chainID
                        )
                        
                        atoms.append(atom)
                        
                        // 更新元素计数
                        elementCounts[element, default: 0] += 1
                    }
                }
            }
        }
        
        // 打印元素统计信息
        print("PDB元素统计:")
        for (element, count) in elementCounts.sorted(by: { $0.value > $1.value }) {
            print("  \(element): \(count)个原子")
        }
        if unknownElementCount > 0 {
            print("发现\(unknownElementCount)个未知元素原子，已标记为X")
        }
        
        // 打印残基统计信息
        print("\n残基统计:")
        print("总共检测到\(residueSet.count)种残基类型")
        
        // 按字母顺序排序残基并打印数量
        print("每种残基的数量:")
        for (residue, count) in residueCountMap.sorted(by: { $0.key < $1.key }) {
            print("  \(residue): \(count)个")
        }
        
        // 打印每条链的残基数量
        print("\n链统计:")
        for (chain, residues) in chainResidues.sorted(by: { $0.key < $1.key }) {
            print("  链\(chain): 包含\(residues.count)个残基")
        }
        
        // 按照残基类型进行分类统计
        let hydrophobicResidues = ["ALA", "LEU", "VAL", "ILE", "MET", "PRO", "GLY"]
        let polarResidues = ["SER", "THR", "ASN", "GLN", "CYS"]
        let acidicResidues = ["ASP", "GLU"]
        let basicResidues = ["LYS", "ARG", "HIS"]
        let aromaticResidues = ["PHE", "TYR", "TRP"]
        
        var hydrophobicCount = 0
        var polarCount = 0
        var acidicCount = 0
        var basicCount = 0
        var aromaticCount = 0
        var otherCount = 0
        
        for (residue, count) in residueCountMap {
            if hydrophobicResidues.contains(residue) {
                hydrophobicCount += count
            } else if polarResidues.contains(residue) {
                polarCount += count
            } else if acidicResidues.contains(residue) {
                acidicCount += count
            } else if basicResidues.contains(residue) {
                basicCount += count
            } else if aromaticResidues.contains(residue) {
                aromaticCount += count
            } else {
                otherCount += count
            }
        }
        
        print("\n残基类型分布:")
        print("  疏水性残基: \(hydrophobicCount)个")
        print("  极性不带电残基: \(polarCount)个")
        print("  带负电(酸性)残基: \(acidicCount)个")
        print("  带正电(碱性)残基: \(basicCount)个")
        print("  芳香族残基: \(aromaticCount)个")
        print("  其他残基: \(otherCount)个")
        
        // 保存PDB原子信息
        pdbAtomsData = atoms
        
        return atoms
    }
    
    private func createSimplifiedAtomSphere(radius: Float, color: UIColor) -> ModelEntity {
        let sphere = ModelEntity(
            mesh: .generateSphere(radius: radius),
            materials: [SimpleMaterial(color: color, isMetallic: false)]
        )
        return sphere
    }
    
    private func createBond(from atom1: ModelEntity, to atom2: ModelEntity, radius: Float) -> ModelEntity? {
        guard atom1 != atom2 else { return nil }
        
        let start = atom1.position
        let end = atom2.position
        let midpoint = (start + end) / 2
        let direction = normalize(end - start)
        let bondLength = length(end - start)
        
        // 创建一个圆柱体表示化学键，增加细分度
        let bondEntity = ModelEntity(
            mesh: .generateCylinder(height: bondLength, radius: radius * 0.8), // 使用更小的半径
            materials: [SimpleMaterial(color: Constants.bondColor, roughness: 0.2, isMetallic: true)]
        )
        bondEntity.position = midpoint
        
        // 设置旋转
        if abs(direction.y) > 0.99 {
            bondEntity.orientation = simd_quatf(angle: direction.y > 0 ? 0 : .pi, axis: [1, 0, 0])
        } else {
            let rotationAxis = cross(SIMD3<Float>(0, 1, 0), direction)
            let rotationAngle = acos(direction.y)
            bondEntity.orientation = simd_quatf(angle: rotationAngle, axis: normalize(rotationAxis))
        }
        
        return bondEntity
    }
    
    // MARK: - Metal渲染
    
    /// 使用Metal进行渲染的方法
    func renderWithMetal(drawable: CAMetalDrawable, renderPassDescriptor: MTLRenderPassDescriptor) {
        guard let commandQueue = metalCommandQueue,
              let pipelineState = pipelineState else {
            print("渲染错误: Metal渲染资源未初始化")
            return
        }
        
        // 创建命令缓冲区
        let commandBuffer = commandQueue.makeCommandBuffer()
        
        // 创建渲染命令编码器
        guard let renderEncoder = commandBuffer?.makeRenderCommandEncoder(descriptor: renderPassDescriptor) else {
            print("无法创建渲染命令编码器")
            return
        }
        
        // 设置渲染管线状态
        renderEncoder.setRenderPipelineState(pipelineState)
        
        // TODO: 在这里设置顶点和片段着色器所需的缓冲区、纹理和其他资源
        // 例如: renderEncoder.setVertexBuffer(vertices, offset: 0, index: ShaderTypes.BufferIndex.meshPositions.rawValue)
        
        // 使用UniformsArray结构体来设置变换矩阵等数据
        var uniformsArray = ShaderTypes.UniformsArray()
        let projectionMatrix = simd_float4x4(1.0) // 示例值，需根据实际情况设置
        let viewMatrix = simd_float4x4(1.0) // 示例值，需根据实际情况设置
        let modelMatrix = simd_float4x4(1.0) // 示例值，需根据实际情况设置
        
        uniformsArray.uniforms[0].projectionMatrix = projectionMatrix
        uniformsArray.uniforms[0].modelViewMatrix = viewMatrix * modelMatrix
        
        // 为着色器设置统一变量
        renderEncoder.setVertexBytes(&uniformsArray, length: MemoryLayout<ShaderTypes.UniformsArray>.size, index: ShaderTypes.BufferIndex.uniforms.rawValue)
        
        // TODO: 绘制几何体
        // 例如: renderEncoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: vertexCount)
        
        // 完成渲染命令编码
        renderEncoder.endEncoding()
        
        // 提交绘制命令到当前可绘制对象
        commandBuffer?.present(drawable)
        
        // 提交命令缓冲区
        commandBuffer?.commit()
    }
    
    // MARK: - RealityView相关
    func setupRealityView(content: RealityViewContent) {
        print("设置RealityView内容")
        
        // 清理之前的内容
        content.entities.removeAll()
        
        // 确保rootEntity存在
        if rootEntity == nil {
            setupScene()
        }
        
        if let rootEntity = rootEntity {
            // 为蛋白质模型添加手势交互能力
            // 在visionOS中使用正确的组件
            rootEntity.components[InputTargetComponent.self] = InputTargetComponent()
            rootEntity.components[CollisionComponent.self] = CollisionComponent(
                shapes: [.generateBox(size: [1, 1, 1])],
                mode: .trigger,
                filter: .sensor
            )
            
            // 将模型初始位置调整到可见的距离
            rootEntity.position = [0, 0, -1.0]
            
            // 如果模型已加载，则应用自适应调整
            if !atomsData.isEmpty {
                adjustModelForVisibility()
                print("已应用自适应屏幕调整")
            }
            
            // 添加到RealityView内容
            content.add(rootEntity)
            print("已将rootEntity添加到RealityView内容")
        }
    }
    
    // 根据实体获取对应的原子索引
    func getEntityAtomIndex(_ entity: ModelEntity) -> Int? {
        print("尝试识别点击的原子实体")
        
        // 首先检查直接引用匹配
        for (index, modelEntity) in atomEntityMap {
            if entity === modelEntity {
                print("找到精确匹配的原子索引: \(index)")
                return index
            }
        }
        
        // 如果没有直接匹配，尝试通过位置进行匹配
        let clickedPosition = entity.position
        
        // 找出最接近的原子
        var closestIndex: Int? = nil
        var closestDistance: Float = Float.greatestFiniteMagnitude
        
        for (index, modelEntity) in atomEntityMap {
            let distance = length(modelEntity.position - clickedPosition)
            if distance < closestDistance {
                closestDistance = distance
                closestIndex = index
            }
        }
        
        // 如果最近距离小于阈值，认为是同一原子
        let distanceThreshold: Float = 0.1
        if let foundIndex = closestIndex, closestDistance < distanceThreshold {
            print("通过位置找到最接近的原子索引: \(foundIndex), 距离: \(closestDistance)")
            return foundIndex
        }
        
        // 如果找不到匹配的原子，查看点击实体的父级
        if let parent = entity.parent {
            if let parentEntity = parent as? ModelEntity {
                print("尝试查找父实体的原子索引")
                return getEntityAtomIndex(parentEntity)
            }
        }
        
        print("无法识别点击的原子实体")
        return nil
    }
    
    // MARK: - 公共访问方法 - 供BillboardRenderer使用
    func getAtomsData() -> [AtomData] {
        return atomsData
    }
    
    func getAtomEntity(at index: Int) -> ModelEntity? {
        return atomEntityMap[index]
    }
    
    func getDisplayMode() -> DisplayMode {
        return displayMode
    }
    
    func getAtomRadius(for element: String) -> Float {
        return Constants.atomRadii[element] ?? 0.25
    }
    
    func getAtomColor(for element: String) -> SIMD4<Float> {
        return Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
    }
    
    // MARK: - Billboard渲染相关
    
    // 增强空间填充模型的颜色
    private func enhanceSpaceFillingColors() {
        for (index, atomData) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                let element = atomData.element
                var material = SimpleMaterial()
                
                // 获取基础颜色
                var baseColor = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                
                // 增强颜色
                var enhancedColor = baseColor
                
                // 根据元素应用特定增强
                switch element {
                case "C":
                    enhancedColor = SIMD4<Float>(0.75, 0.75, 0.75, 1.0) // 碳原子灰色
                case "H":
                    enhancedColor = SIMD4<Float>(1.0, 1.0, 1.0, 1.0) // 氢原子亮白色
                case "O":
                    enhancedColor = SIMD4<Float>(1.0, 0.1, 0.1, 1.0) // 氧原子鲜红色
                case "N":
                    enhancedColor = SIMD4<Float>(0.1, 0.1, 1.0, 1.0) // 氮原子鲜蓝色
                case "S":
                    enhancedColor = SIMD4<Float>(1.0, 0.9, 0.0, 1.0) // 硫原子鲜黄色
                case "P":
                    enhancedColor = SIMD4<Float>(1.0, 0.4, 0.0, 1.0) // 磷原子橙色
                default:
                    // 对其他元素增强饱和度和亮度
                    let brightnessBoost: Float = 1.3
                    enhancedColor.x = min(1.0, enhancedColor.x * brightnessBoost)
                    enhancedColor.y = min(1.0, enhancedColor.y * brightnessBoost)
                    enhancedColor.z = min(1.0, enhancedColor.z * brightnessBoost)
                }
                
                // 应用增强的颜色
                material.color = .init(tint: UIColor(
                    red: CGFloat(enhancedColor.x),
                    green: CGFloat(enhancedColor.y),
                    blue: CGFloat(enhancedColor.z),
                    alpha: CGFloat(enhancedColor.w)))
                
                // 设置材质属性
                material.roughness = .init(floatLiteral: 0.3) // 更光滑
                material.metallic = .init(floatLiteral: 0.15) // 适度金属感
                
                atomEntity.model?.materials = [material]
            }
        }
    }
    
    // MARK: - 蛋白质飘带模型相关
    // 用于存储蛋白质飘带模型的数据结构
    struct RibbonChain {
        var alphaCarbon: [SIMD3<Float>] // Cα原子的坐标
        var residueNumbers: [Int]       // 残基编号
        var residueNames: [String]      // 残基名称
        var chainID: String             // 链ID
        var secondaryStructures: [SecondaryStructure] // 每个残基的二级结构类型
    }
    
    // 用于分段处理飘带的数据结构
    private struct RibbonSegment {
        var points: [SIMD3<Float>]       // 曲线点
        var normals: [SIMD3<Float>]      // 法线
        var structure: SecondaryStructure // 二级结构类型
    }
    
    // 创建蛋白质飘带模型
    private func createProteinRibbon() async {
        print("开始创建蛋白质飘带模型")
        
        // 提取每条链的Cα原子
        let chains = extractChains()
        
        if chains.isEmpty {
            print("未找到有效的蛋白质链")
            return
        }
        
        print("找到\(chains.count)条蛋白质链")
        
        // 隐藏所有原子
        for (_, atomEntity) in atomEntityMap {
            atomEntity.isEnabled = false
        }
        
        // 为每条链创建飘带
        for (chainIndex, chain) in chains.enumerated() {
            if chain.alphaCarbon.count >= 3 {
                // 计算平滑曲线
                let (curvePoints, normals, secondaryStructures) = generateSmoothCurve(chain.alphaCarbon, chain.secondaryStructures)
                
                // 创建飘带几何体
                if let ribbonEntity = createRibbonGeometry(
                    curvePoints: curvePoints,
                    normals: normals,
                    secondaryStructures: secondaryStructures,
                    chainIndex: chainIndex
                ) {
                    // 添加到场景
                    atomsEntity.addChild(ribbonEntity)
                    
                    print("创建了链\(chain.chainID)的飘带，包含\(chain.alphaCarbon.count)个Cα原子")
                    
                    // 每条链处理后暂停一下
                    try? await Task.sleep(nanoseconds: 5_000_000) // 5ms
                }
            }
        }
        
        print("蛋白质飘带模型创建完成")
    }
    
    // 提取每条链的Cα原子和二级结构信息
    private func extractChains() -> [RibbonChain] {
        // 按链ID和残基编号对原子进行分组
        var atomsByChainAndResidue: [String: [Int: [PDBAtom]]] = [:]
        // 存储二级结构信息
        var secondaryStructureByChainAndResidue: [String: [Int: SecondaryStructure]] = [:]
        
        // 解析HELIX和SHEET记录，设置相应残基的二级结构
        // 注意：这里假设PDB解析器已经提取了二级结构信息
        // 在实际应用中，您需要确保这些信息已经正确解析并存储
        
        // 预先填充所有残基为loop结构（默认）
        for (i, atomData) in atomsData.enumerated() {
            if let pdbAtom = getPDBAtom(at: i) {
                let chainID = pdbAtom.chainID
                let residueNumber = pdbAtom.residueNumber
                
                if secondaryStructureByChainAndResidue[chainID] == nil {
                    secondaryStructureByChainAndResidue[chainID] = [:]
                }
                
                // 默认设为loop
                if secondaryStructureByChainAndResidue[chainID]?[residueNumber] == nil {
                    secondaryStructureByChainAndResidue[chainID]?[residueNumber] = .loop
                }
            }
        }
        
        // 模拟设置一些二级结构（实际应用中应从PDB文件中解析）
        // 这里为了演示，随机设置一些二级结构
        for (chainID, residues) in secondaryStructureByChainAndResidue {
            var i = 0
            for residueNumber in residues.keys.sorted() {
                // 简单模式：每10个残基作为一组，轮流设置为helix、sheet、loop
                let pattern = i / 10 % 3
                if pattern == 0 {
                    secondaryStructureByChainAndResidue[chainID]?[residueNumber] = .helix
                } else if pattern == 1 {
                    secondaryStructureByChainAndResidue[chainID]?[residueNumber] = .sheet
                } // 保持其他为loop
                i += 1
            }
        }
        
        // 正常收集原子信息
        for (i, atomData) in atomsData.enumerated() {
            if let pdbAtom = getPDBAtom(at: i) {
                let chainID = pdbAtom.chainID
                let residueNumber = pdbAtom.residueNumber
                
                if atomsByChainAndResidue[chainID] == nil {
                    atomsByChainAndResidue[chainID] = [:]
                }
                
                if atomsByChainAndResidue[chainID]?[residueNumber] == nil {
                    atomsByChainAndResidue[chainID]?[residueNumber] = []
                }
                
                atomsByChainAndResidue[chainID]?[residueNumber]?.append(pdbAtom)
            }
        }
        
        // 为每条链提取Cα原子
        var chains: [RibbonChain] = []
        
        for (chainID, residues) in atomsByChainAndResidue {
            var alphaCarbon: [SIMD3<Float>] = []
            var residueNumbers: [Int] = []
            var residueNames: [String] = []
            var secondaryStructures: [SecondaryStructure] = []
            
            // 按残基编号排序
            let sortedResidues = residues.sorted { $0.key < $1.key }
            
            for (residueNumber, atoms) in sortedResidues {
                // 查找Cα原子
                if let caAtom = atoms.first(where: { $0.atomName == "CA" }) {
                    let position = SIMD3<Float>(caAtom.x, caAtom.y, caAtom.z)
                    alphaCarbon.append(position)
                    residueNumbers.append(residueNumber)
                    residueNames.append(caAtom.residueName)
                    
                    // 添加该残基的二级结构
                    let structure = secondaryStructureByChainAndResidue[chainID]?[residueNumber] ?? .loop
                    secondaryStructures.append(structure)
                }
            }
            
            // 如果链中有足够多的Cα原子，则添加该链
            if alphaCarbon.count >= 3 {
                let chain = RibbonChain(
                    alphaCarbon: alphaCarbon,
                    residueNumbers: residueNumbers,
                    residueNames: residueNames,
                    chainID: chainID,
                    secondaryStructures: secondaryStructures
                )
                chains.append(chain)
            }
        }
        
        return chains
    }
    
    // 获取指定索引处的PDB原子
    private func getPDBAtom(at index: Int) -> PDBAtom? {
        guard index < atomsData.count else { return nil }
        
        // 首先检查是否有保存的PDB原子数据
        if index < pdbAtomsData.count {
            return pdbAtomsData[index]
        }
        
        // 如果没有保存的PDB原子数据，则使用atomsData中的信息构造一个基本的PDB原子
        // 这种情况下我们无法获得准确的残基信息，只能返回默认值
        let atomData = atomsData[index]
        
        // 为保证飘带模型的正常工作，需要特殊处理alpha碳原子
        // 判断是否可能是alpha碳原子 - 使用位置相关的启发式方法
        let isLikelyAlphaCarbon = isPossibleAlphaCarbon(atomData)
        let atomName = isLikelyAlphaCarbon ? "CA" : atomData.element
        
        return PDBAtom(
            element: atomData.element,
            x: atomData.position.x,
            y: atomData.position.y,
            z: atomData.position.z,
            atomName: atomName, // 根据启发式判断可能的原子名称
            residueName: "UNK", // 未知残基
            residueNumber: index, // 使用索引作为残基编号
            chainID: "A" // 默认所有原子都在A链
        )
    }
    
    // 判断原子是否可能是alpha碳原子的辅助方法
    private func isPossibleAlphaCarbon(_ atom: AtomData) -> Bool {
        // 首先检查元素类型，只有碳原子才可能是alpha碳
        guard atom.element.uppercased() == "C" else {
            return false
        }
        
        // 尝试查找相邻的原子，判断是否符合alpha碳的拓扑特征
        // alpha碳通常连接有N原子、C原子和侧链
        var hasConnectionToN = false
        var hasConnectionToC = false
        
        // 检查与当前原子距离在合理范围内的其他原子
        let alphaC_N_BondLength: Float = 1.5 // CA-N键的典型长度约为1.5埃
        let alphaC_C_BondLength: Float = 1.5 // CA-C键的典型长度约为1.5埃
        
        for otherAtom in atomsData {
            if otherAtom.index == atom.index { continue } // 跳过自身
            
            let distance = length(atom.position - otherAtom.position)
            
            // 检查是否存在与N原子的合理距离
            if otherAtom.element.uppercased() == "N" && abs(distance - alphaC_N_BondLength) < 0.3 {
                hasConnectionToN = true
            }
            
            // 检查是否存在与C原子的合理距离
            if otherAtom.element.uppercased() == "C" && abs(distance - alphaC_C_BondLength) < 0.3 {
                hasConnectionToC = true
            }
            
           
            if hasConnectionToN && hasConnectionToC {
                return true
            }
        }
        
        // 对于只有部分信息的结构，我们放宽条件
        // 只要连接有N或C就认为可能是alpha碳
        return hasConnectionToN || hasConnectionToC
    }
    
    // 从Cα原子坐标生成平滑曲线
    private func generateSmoothCurve(_ points: [SIMD3<Float>], _ structures: [SecondaryStructure]) -> (points: [SIMD3<Float>], normals: [SIMD3<Float>], structures: [SecondaryStructure]) {
        guard points.count >= 3 else {
            return (
                points: points,
                normals: Array(repeating: SIMD3<Float>(0, 1, 0), count: points.count),
                structures: structures
            )
        }
        
        // 使用Cardinal样条曲线实现平滑的曲线
        let resolution = 6 // 增加分辨率，使曲线更加平滑
        let tension: Float = 0.3 // 降低曲线张力，使曲线更加平滑
        
        var curvePoints: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var curveStructures: [SecondaryStructure] = []
        
        // 首先对原始路径进行平滑处理
        var smoothedPoints = points
        
        // 多次应用拉普拉斯平滑
        let smoothingIterations = 2
        for _ in 0..<smoothingIterations {
            var newPoints = smoothedPoints
            
            // 保持端点不变
            for i in 1..<(smoothedPoints.count - 1) {
                // 拉普拉斯平滑 - 取前后点的平均值
                newPoints[i] = (smoothedPoints[i-1] + smoothedPoints[i] * 2 + smoothedPoints[i+1]) / 4
            }
            
            smoothedPoints = newPoints
        }
        
        // 增加点之间的间距，避免飘带太拥挤
        var spacedPoints = [SIMD3<Float>]()
        var spacedStructures = [SecondaryStructure]()
        
        // 第一个点保持不变
        spacedPoints.append(smoothedPoints[0])
        spacedStructures.append(structures[0])
        
        for i in 1..<smoothedPoints.count {
            // 获取当前点和前一个点
            let prevPoint = smoothedPoints[i-1]
            let currPoint = smoothedPoints[i]
            
            // 计算方向向量
            let direction = normalize(currPoint - prevPoint)
            
            // 根据二级结构调整间距系数
            let spacingFactor: Float
            if structures[i] == .helix {
                spacingFactor = 1.3 // α-螺旋间距稍大
            } else if structures[i] == .sheet {
                spacingFactor = 1.2 // β-折叠间距适中
            } else {
                spacingFactor = 1.1 // Loop保持相对原始间距
            }
            
            // 计算距离并增加间距
            let originalDistance = distance(prevPoint, currPoint)
            let newDistance = originalDistance * spacingFactor
            
            // 设置新位置
            let newPoint = prevPoint + direction * newDistance
            spacedPoints.append(newPoint)
            spacedStructures.append(structures[i])
        }
        
        // 然后为平滑后的路径生成曲线点
        for i in 0..<(spacedPoints.count - 1) {
            let p0 = i > 0 ? spacedPoints[i - 1] : spacedPoints[i]
            let p1 = spacedPoints[i]
            let p2 = spacedPoints[i + 1]
            let p3 = i < spacedPoints.count - 2 ? spacedPoints[i + 2] : p2 + (p2 - p1)
            
            // 当前残基的二级结构
            let currentStructure = spacedStructures[i]
            
            // 二级结构的连续性检查
            let isStructureStart = i == 0 || spacedStructures[i-1] != currentStructure
            let isStructureEnd = i == spacedStructures.count - 1 || spacedStructures[i+1] != currentStructure
            
            // 调整α-螺旋和β-折叠的分辨率
            let segmentResolution = resolution
            
            for step in 0..<segmentResolution {
                let t = Float(step) / Float(segmentResolution)
                
                // 使用CardinalSpline插值计算曲线点
                let t2 = t * t
                let t3 = t2 * t
                
                let s1 = -tension * t3 + 2 * tension * t2 - tension * t
                let s2 = (2 - tension) * t3 + (tension - 3) * t2 + 1
                let s3 = (tension - 2) * t3 + (3 - 2 * tension) * t2 + tension * t
                let s4 = tension * t3 - tension * t2
                
                let point = p0 * s1 + p1 * s2 + p2 * s3 + p3 * s4
                curvePoints.append(point)
                
                // 计算法线向量 - 使用曲线切线和全局上方向计算
                var tangent = SIMD3<Float>(0, 0, 0)
                if step < segmentResolution - 1 {
                    let nextT = Float(step + 1) / Float(segmentResolution)
                    let nextT2 = nextT * nextT
                    let nextT3 = nextT2 * nextT
                    
                    let nextS1 = -tension * nextT3 + 2 * tension * nextT2 - tension * nextT
                    let nextS2 = (2 - tension) * nextT3 + (tension - 3) * nextT2 + 1
                    let nextS3 = (tension - 2) * nextT3 + (3 - 2 * tension) * nextT2 + tension * nextT
                    let nextS4 = tension * nextT3 - tension * nextT2
                    
                    let nextPoint = p0 * nextS1 + p1 * nextS2 + p2 * nextS3 + p3 * nextS4
                    tangent = normalize(nextPoint - point)
                } else if i < smoothedPoints.count - 2 {
                    tangent = normalize(p2 - point)
                } else {
                    tangent = normalize(point - p1)
                }
                
                // 使用全局上方向和切线计算法线
                let globalUp = SIMD3<Float>(0, 1, 0)
                let right = normalize(cross(tangent, globalUp))
                let correctedNormal = normalize(cross(right, tangent))
                
                normals.append(correctedNormal)
                
                // 保持该点具有与原始残基相同的二级结构
                curveStructures.append(currentStructure)
            }
        }
        
        // 添加最后一个点
        curvePoints.append(spacedPoints.last!)
        
        // 计算最后一点的法线 - 使用倒数第二点到最后一点的方向
        let lastTangent = normalize(spacedPoints.last! - spacedPoints[spacedPoints.count - 2])
        let globalUp = SIMD3<Float>(0, 1, 0)
        let lastRight = normalize(cross(lastTangent, globalUp))
        let lastNormal = normalize(cross(lastRight, lastTangent))
        
        normals.append(lastNormal)
        curveStructures.append(structures.last!)
        
        return (curvePoints, normals, curveStructures)
    }
    
    // 将曲线按二级结构分段 - 添加平滑过渡
    private func segmentBySecondaryStructure(
        curvePoints: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        secondaryStructures: [SecondaryStructure]
    ) -> [RibbonSegment] {
        guard !curvePoints.isEmpty else { return [] }
        
        var segments: [RibbonSegment] = []
        var currentPoints: [SIMD3<Float>] = []
        var currentNormals: [SIMD3<Float>] = []
        var currentStructure = secondaryStructures[0]
        var transitionPoints: Int = 0 // 用于跟踪过渡区域
        
        // 合并相同类型的短段
        var mergedStructures = secondaryStructures
        let minSegmentLength = 5 // 最小段长度
        
        // 第一步：标记极短段
        var segmentStarts: [Int] = [0]
        var currentType = secondaryStructures[0]
        
        for i in 1..<secondaryStructures.count {
            if secondaryStructures[i] != currentType {
                segmentStarts.append(i)
                currentType = secondaryStructures[i]
            }
        }
        
        // 第二步：合并短段
        for i in 0..<(segmentStarts.count - 1) {
            let start = segmentStarts[i]
            let end = (i < segmentStarts.count - 1) ? segmentStarts[i+1] - 1 : secondaryStructures.count - 1
            let length = end - start + 1
            
            // 如果段太短，尝试合并
            if length < minSegmentLength {
                let segmentType = secondaryStructures[start]
                
                // 取前后段的类型，选择不是loop的类型(优先保留二级结构)
                var newType = segmentType
                
                if segmentType == .loop {
                    // 如果当前是loop，检查前后段
                    if i > 0 && secondaryStructures[segmentStarts[i-1]] != .loop {
                        newType = secondaryStructures[segmentStarts[i-1]]
                    } else if i < segmentStarts.count - 1 && secondaryStructures[segmentStarts[i+1]] != .loop {
                        newType = secondaryStructures[segmentStarts[i+1]]
                    }
                }
                
                // 应用新类型
                for j in start...end {
                    mergedStructures[j] = newType
                }
            }
        }
        
        // 使用合并后的结构创建段
        for i in 0..<curvePoints.count {
            let structure = mergedStructures[i]
            
            if i == 0 {
                // 开始新段
                currentPoints = [curvePoints[i]]
                currentNormals = [normals[i]]
                currentStructure = structure
                continue
            }
            
            // 检查结构变化
            if structure != currentStructure {
                // 结构转变 - 添加过渡区
                let transitionLength = 3 // 过渡点数量
                
                if transitionPoints == 0 {
                    // 开始过渡
                    transitionPoints = 1
                    
                    // 继续当前段
                    currentPoints.append(curvePoints[i])
                    currentNormals.append(normals[i])
                } else {
                    // 在过渡中
                    transitionPoints += 1
                    
                    // 添加到当前段
                    currentPoints.append(curvePoints[i])
                    currentNormals.append(normals[i])
                    
                    // 检查是否完成过渡
                    if transitionPoints >= transitionLength {
                        // 保存当前段
                        if !currentPoints.isEmpty {
                            segments.append(RibbonSegment(
                                points: currentPoints,
                                normals: currentNormals,
                                structure: currentStructure
                            ))
                        }
                        
                        // 开始新段
                        currentPoints = [curvePoints[max(0, i-1)], curvePoints[i]] // 包含一个重叠点确保连续性
                        currentNormals = [normals[max(0, i-1)], normals[i]]
                        currentStructure = structure
                        transitionPoints = 0
                    }
                }
            } else {
                // 相同结构 - 重置过渡计数
                transitionPoints = 0
                
                // 继续当前段
                currentPoints.append(curvePoints[i])
                currentNormals.append(normals[i])
            }
        }
        
        // 添加最后一段
        if !currentPoints.isEmpty {
            segments.append(RibbonSegment(
                points: currentPoints,
                normals: currentNormals,
                structure: currentStructure
            ))
        }
        
        return segments
    }
    
    // 为特定二级结构创建几何体
    private func createSegmentGeometry(
        curvePoints: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        secondaryStructure: SecondaryStructure
    ) -> ModelEntity? {
        guard curvePoints.count > 2 else { return nil }
        
        // 根据二级结构设置颜色和宽度
        var color: UIColor
        var ribbonWidth: Float
        
        switch secondaryStructure {
        case .helix:
            color = UIColor(red: 1.0, green: 0.2, blue: 0.2, alpha: 1.0) // 红色
            ribbonWidth = 0.09  // 增加α螺旋的基础宽度
        case .sheet:
            color = UIColor(red: 1.0, green: 0.8, blue: 0.0, alpha: 1.0) // 黄色
            ribbonWidth = 0.06  // 保持β折叠宽度不变
        case .loop:
            color = UIColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0) // 蓝色
            ribbonWidth = 0.03  // 保持loop较窄
        }
        
        // 检查曲线是否足够长
        if secondaryStructure == .helix && curvePoints.count < 10 {
            // 对于太短的α-螺旋，使用普通飘带表示
            return createRibbonGeometryEnhanced(
                curvePoints: curvePoints,
                normals: normals,
                color: color,
                width: ribbonWidth,
                isSheet: false
            )
        } else if secondaryStructure == .helix {
            // 为α-螺旋创建特殊的螺旋状几何体
            return createHelixGeometry(curvePoints: curvePoints, normals: normals, color: color, width: ribbonWidth)
        } else {
            // 为β-折叠和Loop创建改进的飘带几何体
            return createRibbonGeometryEnhanced(
                curvePoints: curvePoints,
                normals: normals,
                color: color,
                width: ribbonWidth,
                isSheet: secondaryStructure == .sheet
            )
        }
    }
    
    // 创建α-螺旋专用的螺旋状几何体
    private func createHelixGeometry(
        curvePoints: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        color: UIColor,
        width: Float
    ) -> ModelEntity? {
        guard curvePoints.count > 3 else { return nil }
        
        // 首先平滑主轴曲线，减少锯齿状
        var smoothedPoints = [SIMD3<Float>]()
        var smoothedNormals = [SIMD3<Float>]()
        
        // 对曲线进行平滑
        for i in 0..<curvePoints.count {
            if i == 0 || i == curvePoints.count - 1 {
                // 保持端点不变
                smoothedPoints.append(curvePoints[i])
                smoothedNormals.append(normals[i])
            } else {
                // 平滑中间点 - 加权平均
                let prev = curvePoints[i-1]
                let curr = curvePoints[i]
                let next = curvePoints[i+1]
                
                // 加权平均，当前点权重较高
                let smoothed = prev * 0.2 + curr * 0.6 + next * 0.2
                smoothedPoints.append(smoothed)
                
                // 平滑法线
                let smoothedNormal = normalize(normals[i-1] * 0.2 + normals[i] * 0.6 + normals[i+1] * 0.2)
                smoothedNormals.append(smoothedNormal)
            }
        }
        
        // 为α-螺旋创建特殊的螺旋状几何体
        var helixVertices: [SIMD3<Float>] = []
        var helixIndices: [UInt32] = []
        var helixNormals: [SIMD3<Float>] = []
        
        // 设置螺旋参数
        let radius = width * 0.9        // 增大螺旋半径
        let pitch = width * 1.2         // 保持螺旋间距不变
        let circleSegments = 12         // 增加横截面分段数，使螺旋更圆滑
        let tubeRadius = width * 0.35   // 显著增加管径
        
        // 确保有足够的点来创建平滑的螺旋
        let minPointsNeeded = max(10, smoothedPoints.count)
        var interpolatedPoints = [SIMD3<Float>]()
        var interpolatedNormals = [SIMD3<Float>]()
        
        // 线性插值创建更多点
        if smoothedPoints.count < minPointsNeeded {
            let step = 1.0 / Float(minPointsNeeded - 1)
            
            for i in 0..<minPointsNeeded {
                let t = min(1.0, Float(i) * step)
                let index = Float(smoothedPoints.count - 1) * t
                let lowerIndex = min(smoothedPoints.count - 1, Int(floor(index)))
                let upperIndex = min(smoothedPoints.count - 1, lowerIndex + 1)
                let fraction = index - Float(lowerIndex)
                
                // 插值位置
                let point = mix(
                    smoothedPoints[lowerIndex], 
                    upperIndex < smoothedPoints.count ? smoothedPoints[upperIndex] : smoothedPoints[lowerIndex], 
                    t: fraction
                )
                
                // 插值法线
                let normal = normalize(mix(
                    smoothedNormals[lowerIndex], 
                    upperIndex < smoothedNormals.count ? smoothedNormals[upperIndex] : smoothedNormals[lowerIndex], 
                    t: fraction
                ))
                
                interpolatedPoints.append(point)
                interpolatedNormals.append(normal)
            }
        } else {
            interpolatedPoints = smoothedPoints
            interpolatedNormals = smoothedNormals
        }
        
        // 计算每个原始曲线点之间应该有多少个螺旋点
        let totalHelixPoints = interpolatedPoints.count
        
        // 先计算全局切线以确保螺旋方向一致
        var pathTangents = [SIMD3<Float>]()
        for i in 0..<interpolatedPoints.count {
            var tangent = SIMD3<Float>(0, 0, 0)
            if i == 0 {
                // 第一点，使用前向差分
                tangent = normalize(interpolatedPoints[1] - interpolatedPoints[0])
            } else if i == interpolatedPoints.count - 1 {
                // 最后一点，使用后向差分
                tangent = normalize(interpolatedPoints[i] - interpolatedPoints[i-1])
            } else {
                // 中间点，使用中心差分
                tangent = normalize(interpolatedPoints[i+1] - interpolatedPoints[i-1])
            }
            pathTangents.append(tangent)
        }
        
        // 创建螺旋点
        for i in 0..<totalHelixPoints {
            // 获取当前点和切线
            let centerPoint = interpolatedPoints[i]
            let tangent = pathTangents[i]
            
            // 使用当前法线和切线创建稳定的坐标系
            let normal = interpolatedNormals[i]
            let correctedNormal = normalize(normal - dot(normal, tangent) * tangent)
            let binormal = normalize(cross(tangent, correctedNormal))
            
            // 计算螺旋角度 - 使其更加均匀
            let helixAngle = Float(i) * 0.8 // 控制螺旋密度
            
            // 创建螺旋偏移
            let offsetX = radius * cos(helixAngle)
            let offsetY = radius * sin(helixAngle)
            
            // 计算偏移的中心点
            let helixCenter = centerPoint + correctedNormal * offsetX + binormal * offsetY
            
            // 创建环形截面
            for j in 0..<circleSegments {
                let angle = Float(j) * 2 * Float.pi / Float(circleSegments)
                
                // 计算环形截面上的点
                let circleOffsetX = tubeRadius * cos(angle)
                let circleOffsetY = tubeRadius * sin(angle)
                
                // 计算最终顶点位置
                let vertex = helixCenter + correctedNormal * circleOffsetX + binormal * circleOffsetY
                helixVertices.append(vertex)
                
                // 计算顶点法线 - 从中心点指向顶点
                let vertexNormal = normalize(vertex - helixCenter)
                helixNormals.append(vertexNormal)
            }
            
            // 创建索引 - 连接相邻环
            if i < totalHelixPoints - 1 {
                for j in 0..<circleSegments {
                    let nextJ = (j + 1) % circleSegments
                    let baseIndex = UInt32(i * circleSegments)
                    
                    // 第一个三角形
                    helixIndices.append(baseIndex + UInt32(j))
                    helixIndices.append(baseIndex + UInt32(nextJ))
                    helixIndices.append(baseIndex + UInt32(circleSegments) + UInt32(j))
                    
                    // 第二个三角形
                    helixIndices.append(baseIndex + UInt32(nextJ))
                    helixIndices.append(baseIndex + UInt32(circleSegments) + UInt32(nextJ))
                    helixIndices.append(baseIndex + UInt32(circleSegments) + UInt32(j))
                }
            }
        }
        
        // 确保网格有效
        guard !helixVertices.isEmpty && !helixIndices.isEmpty else { return nil }
        
        // 创建网格描述符
        var meshDescriptor = MeshDescriptor()
        meshDescriptor.positions = MeshBuffer(helixVertices)
        meshDescriptor.primitives = .triangles(helixIndices)
        meshDescriptor.normals = MeshBuffer(helixNormals)
        
        do {
            let meshResource = try MeshResource.generate(from: [meshDescriptor])
            let helixEntity = ModelEntity(mesh: meshResource)
            
            // 创建材质
            var material = PhysicallyBasedMaterial()
            material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: color)
            material.roughness = 0.1  // 更光滑
            material.metallic = 0.2   // 更有金属感
            
            helixEntity.model?.materials = [material]
            return helixEntity
        } catch {
            print("创建α-螺旋几何体失败: \(error)")
            return nil
        }
    }
    
    // 创建增强版的飘带几何体，适用于β-折叠和Loop
    private func createRibbonGeometryEnhanced(
        curvePoints: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        color: UIColor,
        width: Float,
        isSheet: Bool
    ) -> ModelEntity? {
        guard curvePoints.count > 2 else { return nil }
        
        let halfWidth = width / 2
        
        // 创建顶点和索引
        var vertices: [SIMD3<Float>] = []
        var triangleIndices: [UInt32] = []
        var vertexNormals: [SIMD3<Float>] = [] // 用于光照计算
        
        // 生成飘带的顶点 - 为每个曲线点创建横截面
        for i in 0..<curvePoints.count {
            let point = curvePoints[i]
            let normal = normals[i]
            
            // 计算切线
            var tangent = SIMD3<Float>(0, 0, 0)
            if i < curvePoints.count - 1 {
                tangent = normalize(curvePoints[i + 1] - point)
            } else if i > 0 {
                tangent = normalize(point - curvePoints[i - 1])
            }
            
            // 确保法线和切线是垂直的
            let correctedNormal = normalize(normal - dot(normal, tangent) * tangent)
            
            // 计算横向向量
            let crossVec = normalize(cross(tangent, correctedNormal))
            
            // β-折叠特殊处理 - 为末端创建箭头效果
            var localWidth = halfWidth
            if isSheet {
                // 检测是否处于β-折叠的末端区域
                let progress = Float(i) / Float(max(1, curvePoints.count - 1))
                if progress > 0.8 {
                    // 在β-折叠末端创建渐进式扩展，模拟箭头效果
                    let factor = 1.0 + (progress - 0.8) * 5.0 * 1.5 // 最大扩展到1.5倍
                    localWidth = halfWidth * factor
                }
            }
            
            // 创建更平滑的横截面 - 添加中间点使飘带更加圆润
            let sidePointCount = 4 // 每侧的点数
            
            for j in 0...sidePointCount {
                // 计算偏转角度 - 从上到下
                let angle = Float.pi * Float(j) / Float(sidePointCount)
                
                // 计算偏移向量 (结合normal和crossVec)
                let offsetVec = correctedNormal * cos(angle) + crossVec * sin(angle)
                
                // 添加顶点
                let vertexPosition = point + offsetVec * localWidth
                vertices.append(vertexPosition)
                
                // 添加法线 - 用于正确的光照计算
                vertexNormals.append(offsetVec)
            }
            
            // 生成三角形索引
            if i < curvePoints.count - 1 {
                let baseIndex = UInt32(i * (sidePointCount + 1))
                
                for j in 0..<sidePointCount {
                    // 每个截面之间连接两个三角形
                    // 第一个三角形
                    triangleIndices.append(baseIndex + UInt32(j))
                    triangleIndices.append(baseIndex + UInt32(j + 1))
                    triangleIndices.append(baseIndex + UInt32(sidePointCount + 1) + UInt32(j))
                    
                    // 第二个三角形
                    triangleIndices.append(baseIndex + UInt32(j + 1))
                    triangleIndices.append(baseIndex + UInt32(sidePointCount + 1) + UInt32(j + 1))
                    triangleIndices.append(baseIndex + UInt32(sidePointCount + 1) + UInt32(j))
                }
            }
        }
        
        // 确保顶点数组不为空且索引有效
        guard !vertices.isEmpty && vertices.count >= 3 else { return nil }
        guard !triangleIndices.isEmpty && triangleIndices.count % 3 == 0 else { return nil }
        
        // 创建网格描述符和资源
        var meshDescriptor = MeshDescriptor()
        meshDescriptor.positions = MeshBuffer(vertices)
        meshDescriptor.primitives = .triangles(triangleIndices)
        meshDescriptor.normals = MeshBuffer(vertexNormals)
        
        do {
            let meshResource = try MeshResource.generate(from: [meshDescriptor])
            let segmentEntity = ModelEntity(mesh: meshResource)
            
            // 设置材质 - 使用更高质量的材质设置
            var material = PhysicallyBasedMaterial()
            material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: color)
            material.roughness = 0.2  // 更光滑
            material.metallic = 0.1   // 轻微金属感
            
            // β-折叠特殊处理
            if isSheet {
                material.roughness = 0.3
            }
            
            segmentEntity.model?.materials = [material]
            return segmentEntity
        } catch {
            print("创建增强飘带几何体失败: \(error)")
            return nil
        }
    }
    
    // 创建飘带几何体
    private func createRibbonGeometry(
        curvePoints: [SIMD3<Float>], 
        normals: [SIMD3<Float>], 
        secondaryStructures: [SecondaryStructure],
        chainIndex: Int
    ) -> ModelEntity? {
        guard curvePoints.count > 3, curvePoints.count == normals.count, curvePoints.count == secondaryStructures.count else { return nil }
        
        // 创建顶点和索引
        var vertices: [SIMD3<Float>] = []
        var triangleIndices: [UInt32] = []
        var vertexColors: [SIMD4<Float>] = [] // 用于存储每个顶点的颜色
        
        // 为每种二级结构定义颜色
        let helixColor = SIMD4<Float>(1.0, 0.2, 0.2, 1.0)   // 红色 - α螺旋
        let sheetColor = SIMD4<Float>(1.0, 0.8, 0.0, 1.0)   // 黄色 - β折叠
        let loopColor = SIMD4<Float>(0.2, 0.4, 0.8, 1.0)    // 蓝色 - loop
        
        // 生成飘带的顶点和颜色
        for i in 0..<curvePoints.count {
            let point = curvePoints[i]
            let normal = normals[i]
            let structure = secondaryStructures[i]
            
            // 根据二级结构调整飘带宽度
            let ribbonWidth: Float
            switch structure {
            case .helix:
                ribbonWidth = 0.07 // α螺旋更宽
            case .sheet:
                ribbonWidth = 0.06 // β折叠较宽
            case .loop:
                ribbonWidth = 0.03 // loop较窄
            }
            let ribbonHalfWidth = ribbonWidth / 2
            
            // 计算垂直于曲线和法线的向量
            var tangent = SIMD3<Float>(0, 0, 0)
            if i < curvePoints.count - 1 {
                tangent = normalize(curvePoints[i + 1] - point)
            } else if i > 0 {
                tangent = normalize(point - curvePoints[i - 1])
            }
            
            // 确保法线和切线是垂直的
            let correctedNormal = normalize(normal - dot(normal, tangent) * tangent)
            
            // 计算飘带的两侧顶点
            let crossVec = normalize(cross(tangent, correctedNormal))
            let leftPoint = point - crossVec * ribbonHalfWidth
            let rightPoint = point + crossVec * ribbonHalfWidth
            
            // 添加顶点
            vertices.append(leftPoint)
            vertices.append(rightPoint)
            
            // 根据二级结构设置颜色
            var color: SIMD4<Float>
            switch structure {
            case .helix:
                color = helixColor
            case .sheet:
                color = sheetColor
                
                // 对于β折叠，我们添加额外处理来创建箭头状效果
                if i > 0 && i < curvePoints.count - 1 {
                    // 检查是否处于β折叠末端附近
                    let isNearEnd = i % 10 == 9
                    if isNearEnd && structure == .sheet {
                        // 在β折叠末端创建箭头效果，略微加宽
                        let arrowWidth = ribbonHalfWidth * 1.5
                        vertices[vertices.count - 2] = leftPoint - crossVec * arrowWidth
                        vertices[vertices.count - 1] = rightPoint + crossVec * arrowWidth
                    }
                }
            case .loop:
                color = loopColor
            }
            
            // 添加顶点颜色
            vertexColors.append(color)
            vertexColors.append(color)
            
            // 生成三角形索引
            if i < curvePoints.count - 1 {
                let baseIndex = UInt32(i * 2)
                // 第一个三角形
                triangleIndices.append(baseIndex)
                triangleIndices.append(baseIndex + 1)
                triangleIndices.append(baseIndex + 2)
                // 第二个三角形
                triangleIndices.append(baseIndex + 1)
                triangleIndices.append(baseIndex + 3)
                triangleIndices.append(baseIndex + 2)
            }
        }
        
        // 确保顶点数组不为空且索引有效
        guard !vertices.isEmpty && vertices.count >= 3 else {
            print("飘带几何体顶点不足")
            return nil
        }
        
        guard !triangleIndices.isEmpty && triangleIndices.count % 3 == 0 else {
            print("飘带几何体三角形索引无效")
            return nil
        }
        
        // 创建网格描述符
        var meshDescriptor = MeshDescriptor()
        meshDescriptor.positions = MeshBuffer(vertices)
        meshDescriptor.primitives = .triangles(triangleIndices)
        
        // 添加颜色信息
        // MeshDescriptor没有直接的colors属性，需要使用其他方法处理顶点颜色
        // 创建网格资源
        do {
            let meshResource = try MeshResource.generate(from: [meshDescriptor])
            let ribbonEntity = ModelEntity(mesh: meshResource)
            
            // 创建自定义材质
            var material = PhysicallyBasedMaterial()
            
            // 根据二级结构使用平均颜色
            // 统计各种二级结构的数量
            let helixCount = secondaryStructures.filter { $0 == .helix }.count
            let sheetCount = secondaryStructures.filter { $0 == .sheet }.count
            let loopCount = secondaryStructures.filter { $0 == .loop }.count
            
            // 选择主要的二级结构类型
            var primaryColor: UIColor
            if helixCount >= sheetCount && helixCount >= loopCount {
                // 如果主要是α-螺旋，使用红色
                primaryColor = UIColor(red: 1.0, green: 0.2, blue: 0.2, alpha: 1.0)
            } else if sheetCount >= helixCount && sheetCount >= loopCount {
                // 如果主要是β-折叠，使用黄色
                primaryColor = UIColor(red: 1.0, green: 0.8, blue: 0.0, alpha: 1.0)
            } else {
                // 如果主要是loop，使用蓝色
                primaryColor = UIColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0)
            }
            
            material.baseColor = PhysicallyBasedMaterial.BaseColor(tint: primaryColor)
            material.roughness = 0.5
            material.metallic = 0.0
            
            // 设置材质
            ribbonEntity.model?.materials = [material]
            
            // 为不同二级结构创建单独的实体
            let segments = segmentBySecondaryStructure(
                curvePoints: curvePoints,
                normals: normals,
                secondaryStructures: secondaryStructures
            )
            
            for segment in segments {
                if let segmentEntity = createSegmentGeometry(
                    curvePoints: segment.points,
                    normals: segment.normals,
                    secondaryStructure: segment.structure
                ) {
                    ribbonEntity.addChild(segmentEntity)
                }
            }
            
            return ribbonEntity
        } catch {
            print("创建飘带几何体失败: \(error)")
            return nil
        }
    }
    
    // 清除特定于显示模式的实体
    private func clearDisplayModeSpecificEntities() {
        // 清除表面模型实体
        let surfaceEntities = atomsEntity.children.filter { $0.name == "protein_surface" }
        for entity in surfaceEntities {
            entity.removeFromParent()
        }
        
        // 清除atomsEntity中的非原子实体，但保留选中的原子实体
        let nonAtomEntities = atomsEntity.children.filter { entity in
            // 检查该实体是否为原子实体（在atomEntityMap中）
            let isAtomEntity = atomEntityMap.values.contains { $0 === entity }
            // 如果不是原子实体并且不是表面实体（已在前面处理），则需要移除
            return !isAtomEntity && entity.name != "protein_surface"
        }
        
        for entity in nonAtomEntities {
            entity.removeFromParent()
        }
    }
    
    // 添加自动调整模型大小和位置的方法(怀疑这里有问题）
    private func adjustModelForVisibility() {
        print("自动调整模型大小和位置以适应屏幕")
        
        guard !atomsData.isEmpty else {
            print("没有原子数据，无法调整视图")
            return
        }
        
        guard let rootEntity = rootEntity else { return }
        
        // 计算边界
        var minBounds = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var maxBounds = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)
        
        for atomData in atomsData {
            let position = atomData.position
            let element = atomData.element
            let radius = (Constants.atomRadii[element] ?? 0.04) * 1.2
            
            let atomMin = position - SIMD3<Float>(radius, radius, radius)
            let atomMax = position + SIMD3<Float>(radius, radius, radius)
            
            minBounds = min(minBounds, atomMin)
            maxBounds = max(maxBounds, atomMax)
        }
        
        let center = (minBounds + maxBounds) * 0.5
        let size = maxBounds - minBounds
        let maxDimension = max(max(size.x, size.y), size.z)
        
        var scaleFactor: Float = 1.0
        if maxDimension > 0.001 {
            scaleFactor = 1.0 / maxDimension
            scaleFactor = min(max(scaleFactor, 0.001), 5.0)
        }
        
        // ⚡⚡⚡ 关键补充
        atomsEntity.position = -center
        atomsEntity.scale = [1.0, 1.0, 1.0] // 重置atomsEntity的scale，防止连续叠加
        
        bondsEntity.position = -center
        bondsEntity.scale = [1.0, 1.0, 1.0] // bondsEntity也重置
        
        // 最后统一调整rootEntity的缩放
        rootEntity.scale = [scaleFactor, scaleFactor, scaleFactor]
        //这里是有关蛋白质分子位置的，如果分子后面没有显示全就调整这个值，改这里
        rootEntity.position.z = 0 // 保证模型处在合适z轴
        
        print("调整完成: center=\(center), scale=\(scaleFactor)")
    }


    // MARK: - 视口管理方法
    @MainActor
    func ensureModelInViewport() {
        guard let rootEntity = rootEntity, !atomsData.isEmpty else { return }
        
        // 获取当前缩放
        let currentScale = rootEntity.scale.x
        
        // 限制最小和最大缩放值，防止模型过小或过大
        let minScale: Float = 0.01
        let maxScale: Float = 10.0
        
        if currentScale < minScale || currentScale > maxScale {
            // 如果缩放超出范围，重置为有效范围内
            let newScale = max(minScale, min(maxScale, currentScale))
            rootEntity.scale = [newScale, newScale, newScale]
        }
        
        // 确保模型Z轴位置在合理范围内（不要太远或太近）
        let minZ: Float = -5.0
        let maxZ: Float = -0.1
        
        if rootEntity.position.z < minZ || rootEntity.position.z > maxZ {
            rootEntity.position.z = max(minZ, min(maxZ, rootEntity.position.z))
        }
        
        // 限制XY位置，防止模型完全离开视野
        let boundaryLimit: Float = 3.0 * currentScale
        rootEntity.position.x = max(-boundaryLimit, min(boundaryLimit, rootEntity.position.x))
        rootEntity.position.y = max(-boundaryLimit, min(boundaryLimit, rootEntity.position.y))
    }
    
    @MainActor
    func scale(by factor: Float) {
        guard let rootEntity = rootEntity else { return }

        let minScale: Float = 0.1
        let maxScale: Float = 5.0

        // 获取当前缩放值
        let currentScale = rootEntity.scale.x
        var newScale = currentScale * factor

        // 限制缩放范围
        newScale = min(max(newScale, minScale), maxScale)

        // 更新所有子实体的缩放
        atomsEntity.scale = SIMD3<Float>(repeating: newScale)
        bondsEntity.scale = SIMD3<Float>(repeating: newScale)

        // 保持居中位置不偏移
        atomsEntity.position = -getModelCenter() * newScale
        bondsEntity.position = -getModelCenter() * newScale
    }
    
    private func getModelCenter() -> SIMD3<Float> {
        var minBounds = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var maxBounds = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)

        for atom in atomsData {
            let position = atom.position
            minBounds = min(minBounds, position)
            maxBounds = max(maxBounds, position)
        }

        return (minBounds + maxBounds) / 2
    }
    
    // 帮助函数 - 线性插值
    private func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, t: Float) -> SIMD3<Float> {
        return a * (1 - t) + b * t
    }

    // 获取选中原子列表
    func getSelectedAtoms() -> Set<Int> {
        return selectedAtoms
    }
    
    private func createProteinSurface() async {
        print("创建表面模型")
        
        // 创建表面实体
        let surfaceEntity = ModelEntity()
        surfaceEntity.name = "protein_surface"
        
        // 根据残基类型创建不同颜色的材质字典
        var residueMaterials: [String: PhysicallyBasedMaterial] = [:]
        
        // 设置通用透明度
        let transparencyLevel: Float = 0.4  // 降低透明度从0.3到0.2使模型更透明
        
        // 疏水性残基 - 灰色
        var hydrophobicMaterial = PhysicallyBasedMaterial()
        hydrophobicMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor.gray.withAlphaComponent(CGFloat(transparencyLevel)))
        hydrophobicMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
        hydrophobicMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.5)
        hydrophobicMaterial.blending = .transparent(opacity: .init(floatLiteral: transparencyLevel))
        
        // 极性不带电残基 - 绿色
        var polarMaterial = PhysicallyBasedMaterial()
        polarMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor.green.withAlphaComponent(CGFloat(transparencyLevel)))
        polarMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
        polarMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.5)
        polarMaterial.blending = .transparent(opacity: .init(floatLiteral: transparencyLevel))
        
        // 带负电（酸性）残基 - 红色
        var acidicMaterial = PhysicallyBasedMaterial()
        acidicMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor.red.withAlphaComponent(CGFloat(transparencyLevel)))
        acidicMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
        acidicMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.5)
        acidicMaterial.blending = .transparent(opacity: .init(floatLiteral: transparencyLevel))
        
        // 带正电（碱性）残基 - 蓝色
        var basicMaterial = PhysicallyBasedMaterial()
        basicMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor.blue.withAlphaComponent(CGFloat(transparencyLevel)))
        basicMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
        basicMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.5)
        basicMaterial.blending = .transparent(opacity: .init(floatLiteral: transparencyLevel))
        
        // 芳香族残基 - 紫色
        var aromaticMaterial = PhysicallyBasedMaterial()
        aromaticMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor.purple.withAlphaComponent(CGFloat(transparencyLevel)))
        aromaticMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
        aromaticMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.5)
        aromaticMaterial.blending = .transparent(opacity: .init(floatLiteral: transparencyLevel))
        
        // 默认材质 - 浅灰色
        var defaultMaterial = PhysicallyBasedMaterial()
        defaultMaterial.baseColor = PhysicallyBasedMaterial.BaseColor(tint: UIColor.lightGray.withAlphaComponent(CGFloat(transparencyLevel)))
        defaultMaterial.metallic = PhysicallyBasedMaterial.Metallic(floatLiteral: 0.0)
        defaultMaterial.roughness = PhysicallyBasedMaterial.Roughness(floatLiteral: 0.5)
        defaultMaterial.blending = .transparent(opacity: .init(floatLiteral: transparencyLevel))
        
        // 将残基名称映射到材质
        // 疏水性残基：ALA, LEU, VAL
        residueMaterials["ALA"] = hydrophobicMaterial
        residueMaterials["LEU"] = hydrophobicMaterial
        residueMaterials["VAL"] = hydrophobicMaterial
        residueMaterials["ILE"] = hydrophobicMaterial
        residueMaterials["MET"] = hydrophobicMaterial
        residueMaterials["PRO"] = hydrophobicMaterial
        residueMaterials["GLY"] = hydrophobicMaterial
        
        // 极性不带电残基：SER, THR, ASN
        residueMaterials["SER"] = polarMaterial
        residueMaterials["THR"] = polarMaterial
        residueMaterials["ASN"] = polarMaterial
        residueMaterials["GLN"] = polarMaterial
        residueMaterials["CYS"] = polarMaterial
        
        // 带负电（酸性）残基：ASP, GLU
        residueMaterials["ASP"] = acidicMaterial
        residueMaterials["GLU"] = acidicMaterial
        
        // 带正电（碱性）残基：LYS, ARG
        residueMaterials["LYS"] = basicMaterial
        residueMaterials["ARG"] = basicMaterial
        residueMaterials["HIS"] = basicMaterial
        
        // 芳香族残基：PHE, TYR, TRP
        residueMaterials["PHE"] = aromaticMaterial
        residueMaterials["TYR"] = aromaticMaterial
        residueMaterials["TRP"] = aromaticMaterial
        
        // 为每个原子创建球体 - 显著缩小半径
        let scaleFactor: Float = 0.4 // 将原来的0.6缩小到0.4
        
        for (i, atom) in atomsData.enumerated() {
            // 获取原始半径并缩小
            let originalRadius = getAtomRadius(element: atom.element)
            let radius = originalRadius * scaleFactor
            
            // 获取该原子所属的残基信息
            var residueName = "UNK"
            if let pdbAtom = getPDBAtom(at: i) {
                residueName = pdbAtom.residueName
            }
            
            // 根据残基类型选择材质
            let material = residueMaterials[residueName] ?? defaultMaterial
            
            let sphere = ModelEntity(mesh: .generateSphere(radius: radius))
            sphere.position = atom.position
            sphere.model?.materials = [material]
            surfaceEntity.addChild(sphere)
        }
        
        // 整体缩小表面模型
        surfaceEntity.scale = [0.85, 0.85, 0.85]
        
        // 添加到场景
        atomsEntity.addChild(surfaceEntity)
    }
    
    private func generateSurfaceMesh() -> [Vertex] {
        var vertices: [Vertex] = []
        
        // 遍历所有原子
        for atom in atomsData {
            let radius = getAtomRadius(element: atom.element)
            let position = atom.position
            
            // 为每个原子生成球面顶点
            let segments = 16
            let rings = 8
            
            for ring in 0..<rings {
                let phi = Float(ring) * .pi / Float(rings)
                let sinPhi = sin(phi)
                let cosPhi = cos(phi)
                
                for segment in 0..<segments {
                    let theta = Float(segment) * 2 * .pi / Float(segments)
                    let sinTheta = sin(theta)
                    let cosTheta = cos(theta)
                    
                    // 计算顶点位置
                    let x = position.x + radius * sinPhi * cosTheta
                    let y = position.y + radius * sinPhi * sinTheta
                    let z = position.z + radius * cosPhi
                    
                    // 计算法线
                    let normal = SIMD3<Float>(sinPhi * cosTheta, sinPhi * sinTheta, cosPhi)
                    
                    // 创建顶点
                    let vertex = Vertex(
                        position: SIMD3<Float>(x, y, z),
                        normal: normal,
                        index: UInt32(vertices.count)
                    )
                    
                    vertices.append(vertex)
                }
            }
        }
        
        return vertices
    }
    
    private func generateSphereVertices(center: SIMD3<Float>, radius: Float) -> [Vertex] {
        var vertices: [Vertex] = []
        let segments = 16 // 球体分段数
        
        // 生成球面顶点
        for i in 0...segments {
            let phi = Float.pi * Float(i) / Float(segments)
            let sinPhi = sin(phi)
            let cosPhi = cos(phi)
            
            for j in 0...segments {
                let theta = 2.0 * Float.pi * Float(j) / Float(segments)
                let sinTheta = sin(theta)
                let cosTheta = cos(theta)
                
                // 计算顶点位置
                let x = center.x + radius * sinPhi * cosTheta
                let y = center.y + radius * sinPhi * sinTheta
                let z = center.z + radius * cosPhi
                
                // 计算法线（从球心指向表面）
                let normal = normalize(SIMD3<Float>(sinPhi * cosTheta, sinPhi * sinTheta, cosPhi))
                
                vertices.append(Vertex(
                    position: SIMD3<Float>(x, y, z),
                    normal: normal,
                    index: UInt32(vertices.count)
                ))
            }
        }
        
        return vertices
    }
    
    private func generateSphereIndices(startIndex: UInt32) -> [UInt32] {
        var indices: [UInt32] = []
        let segments = 16 // 球体分段数
        
        // 生成三角形索引
        for i in 0..<segments {
            for j in 0..<segments {
                let first = startIndex + UInt32(i * (segments + 1) + j)
                let second = first + 1
                let third = startIndex + UInt32((i + 1) * (segments + 1) + j)
                let fourth = third + 1
                
                // 第一个三角形
                indices.append(first)
                indices.append(second)
                indices.append(third)
                
                // 第二个三角形
                indices.append(second)
                indices.append(fourth)
                indices.append(third)
            }
        }
        
        return indices
    }
    
    private func getAtomRadius(element: String) -> Float {
        // 返回原子的van der Waals半径（单位：埃米）
        switch element {
        case "H": return 1.20
        case "C": return 1.70
        case "N": return 1.55
        case "O": return 1.52
        case "S": return 1.80
        case "P": return 1.80
        default: return 1.50 // 默认值
        }
    }
}

// MARK: - String Extensions
extension String {
    subscript (bounds: CountableClosedRange<Int>) -> String {
        let start = index(startIndex, offsetBy: bounds.lowerBound)
        let end = index(startIndex, offsetBy: bounds.upperBound)
        return String(self[start...end])
    }
}




