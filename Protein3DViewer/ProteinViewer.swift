import SwiftUI
import RealityKit
import Metal
import MetalKit
import Combine
import Foundation

@MainActor
class ProteinViewer: ObservableObject {
    // MARK: - Display Mode
    enum DisplayMode {
        case ballAndStick    // 球棍模型
        case spaceFilling    // 空间填充模型
        case backbone        // 骨架模型
        case vanDerWaals     // 使用真实Van der Waals半径的空间填充模型
    }
    
    // MARK: - Data Types
    struct AtomData {
        let element: String
        let position: SIMD3<Float>
        let index: Int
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
            "H": 0.030, // 从0.025增加到0.030
            "C": 0.040, // 从0.035增加到0.040
            "N": 0.038, // 从0.032增加到0.038
            "O": 0.035, // 从0.031增加到0.035
            "P": 0.042, // 从0.036增加到0.042
            "S": 0.043, // 从0.036增加到0.043
            "FE": 0.045, // 从0.04增加到0.045
            "ZN": 0.042, // 从0.04增加到0.042
            "MG": 0.041, // 从0.04增加到0.041
            "CA": 0.047, // 从0.04增加到0.047
            
            "CL": 0.044, // 从0.04增加到0.044
            "F": 0.038,  // 从0.034增加到0.038
            "BR": 0.045, // 从0.04增加到0.045
            "I": 0.048,  // 从0.042增加到0.048
            
            "CU": 0.045, // 从0.04增加到0.045
            "MN": 0.043, // 从0.04增加到0.043
            "CO": 0.042, // 从0.04增加到0.042
            "NI": 0.041, // 从0.04增加到0.041
            
            "NA": 0.045, // 从0.04增加到0.045
            "K": 0.050,  // 从0.044增加到0.050
            
            "B": 0.038,  // 从0.034增加到0.038
            "X": 0.055   // 从0.05增加到0.055
        ]
        
        
        static let maxAtoms = 1000
        static let bondRadius: Float = 0.01 // 从0.02减小到0.01，使键更细
        static let bondMaxLength: Float = 2.0
        static let measurementLineRadius: Float = 0.02
        static let bondColor: UIColor = .lightGray // 改为浅灰色使键看起来更精细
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
        }
    }
    
    // MARK: - Public Methods
    func getScene() -> Entity? {
        return rootEntity
    }
    
    func loadPDBFile(from url: URL, lowQualityMode: Bool = true) async throws {
        // 设置状态
        isLoading = true
        loadingProgress = 0.0
        errorMessage = nil
        objectWillChange.send()
        
        print("开始加载PDB文件: \(url.lastPathComponent), 低质量模式: \(lowQualityMode)")
        
        do {
            // 清理当前模型
            clearCurrentModel()
            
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
            
            // 居中模型
            centerModel()
            print("模型已居中")
            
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
            
            // 获取或创建该元素的网格资源
            if meshResources[element] == nil {
                var radius: Float = 0.0
                
                // 获取真实的Van der Waals半径
                if displayMode == .vanDerWaals, let atomElement = AtomElement(string: element) {
                    radius = atomElement.radiusForRendering // 使用AtomElement提供的转换后的半径
                } else {
                    radius = Constants.atomRadii[element] ?? 0.25  // 使用常量中定义的半径
                }
                
                // 使用较高的细分度来提高球体质量
                let subdivision = lowQualityMode ? 12 : 24  // 增加细分度
                meshResources[element] = .generateSphere(radius: radius)
            }
            
            if let mesh = meshResources[element] {
                // 使用共享网格创建原子实体
                let atomEntity = ModelEntity(mesh: mesh)
                atomEntity.position = atomData.position
                
                // 设置材质 - 使用更高质量的材质
                var material = SimpleMaterial()
                
                // 使用AtomElement的颜色或常量中的颜色
                var colorRGBA: SIMD4<Float>
                if displayMode == .vanDerWaals, let atomElement = AtomElement(string: element) {
                    let atomColor = atomElement.color
                    colorRGBA = SIMD4<Float>(atomColor.r, atomColor.g, atomColor.b, atomColor.a)
                } else {
                    colorRGBA = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0) // 默认紫色
                }
                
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
        
        // 在球棍模型或骨架模型下创建化学键
        if displayMode == .ballAndStick || displayMode == .backbone {
            // 暂时不创建球棍模型的键
            // 球棍模型下始终创建键，不考虑原子数量
            // if displayMode == .ballAndStick {
            //    print("球棍模型：准备创建化学键，总原子数：\(atomsData.count)")
            //    await createSimpleBonds()
            // }
            // 骨架模型下，仅当原子数量较少时创建键
            if displayMode == .backbone && !lowQualityMode && atomsData.count < 100 {
                await createSimpleBonds()
            }
        }
        
        // 在空间填充模型或真实VDW模式下，优化原子间距离以使其更贴合
        if displayMode == .spaceFilling || displayMode == .vanDerWaals {
            await optimizeSpaceFillingPositions()
        }
        
        // 如果使用真实Van der Waals半径，根据不同原子类型应用特殊调整
        if displayMode == .vanDerWaals {
            await adjustVanDerWaalsScaling()
        }
    }
    
    // 添加新方法调整Van der Waals模式的缩放
    private func adjustVanDerWaalsScaling() async {
        // 针对真实VDW半径的整体缩放调整
        // 一些情况下可能需要整体缩小或放大以适应视野
        let vdwScaleFactor: Float = 1.2  // 可以根据需要调整
        
        for (index, atomData) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                let element = atomData.element
                // 针对不同元素应用特定的缩放调整
                if element == "H" {
                    // 氢原子在空间填充模型中常常需要调整大小
                    atomEntity.scale = [vdwScaleFactor * 0.8, vdwScaleFactor * 0.8, vdwScaleFactor * 0.8]
                } else {
                    atomEntity.scale = [vdwScaleFactor, vdwScaleFactor, vdwScaleFactor]
                }
                
                // 每处理几个原子后释放一下线程
                if index % 20 == 0 {
                    try? await Task.sleep(nanoseconds: 1_000_000) // 1ms
                }
            }
        }
    }
    
    // 修改optimizeSpaceFillingPositions方法，改进原子间的紧凑算法，确保空间填充模型中原子之间无间隙
    private func optimizeSpaceFillingPositions() async {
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
                    } else if distance < idealDistance * 2.5 {
                        // 原子太远，需要拉近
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
        let bondRadius: Float = Constants.bondRadius * 0.8 // 进一步减小半径使键更细
        let bondThreshold: Float = 1.8 // 从1.6增加到1.8埃，让更多键能被检测到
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
                    
                    // 使用圆柱体表示化学键
                    let bondEntity = ModelEntity(
                        mesh: .generateCylinder(height: distance, radius: bondRadius),
                        materials: [SimpleMaterial(color: .lightGray, roughness: 0.3, isMetallic: false)]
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
    
    // MARK: - Display Mode Control
    func updateDisplayMode(_ mode: DisplayMode) async {
        let previousMode = displayMode
        displayMode = mode
        
        print("显示模式从\(previousMode)切换到\(mode)")
        
        // 如果切换到球棍模型且之前不是球棍模型，重新创建化学键
        if displayMode == .ballAndStick && previousMode != .ballAndStick {
            print("切换到球棍模型，暂时不生成化学键")
            // 清空现有键
            bondsEntity.children.removeAll()
            // 暂时不创建新的键
            // await createSimpleBonds()
            // 确保键可见
            // showBonds = true
        }
        
        // 立即应用优化
        if displayMode == .spaceFilling || displayMode == .vanDerWaals {
            await optimizeSpaceFillingPositions()
        } else {
            updateAtomDisplay()
        }
        
        // 确保球棍模型下键始终可见
        if displayMode == .ballAndStick {
            showBonds = false
            bondsEntity.isEnabled = false
            print("球棍模型：暂时禁用键显示")
        } else {
            bondsEntity.isEnabled = (displayMode == .backbone && showBonds)
        }
        
        // 如果是空间填充模型，应用深度着色
        if displayMode == .spaceFilling || displayMode == .vanDerWaals {
            applySimplifiedDepthShading()
        }
        
        objectWillChange.send()
    }
    
    private func updateAtomDisplay() {
        // 更新原子显示根据不同模式
        for (index, atomData) in atomsData.enumerated() {
            if let atomEntity = atomEntityMap[index] {
                let element = atomData.element
                let baseRadius = Constants.atomRadii[element] ?? 0.25
                
                var scaleFactor: Float = 1.0
                var radiusMultiplier: Float = 1.0
                
                switch displayMode {
                case .ballAndStick:
                    scaleFactor = 0.6 // 从0.8减小到0.6，使球体更小，更好地展示键的结构
                    radiusMultiplier = 1.0
                    
                    // 为球棍模型设置颜色
                    if var material = atomEntity.model?.materials.first as? SimpleMaterial {
                        // 为碳原子设置灰色
                        if element == "C" {
                            material.color = .init(tint: UIColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0))
                            atomEntity.model?.materials = [material]
                        }
                        // 其他元素颜色保持不变
                    }
                    
                case .spaceFilling:
                    // 空间填充模型不在这里设置scale，交由optimizeSpaceFillingPositions处理
                    // 不做任何操作，让优化函数处理
                    continue
                case .backbone:
                    scaleFactor = 0.8
                    radiusMultiplier = 1.0
                    // 在骨架模式下，可以根据元素类型决定是否显示
                    atomEntity.isEnabled = element == "C" || element == "N" || element == "O"
                    
                    // 为骨架模型设置颜色
                    if var material = atomEntity.model?.materials.first as? SimpleMaterial {
                        // 为碳原子设置灰色
                        if element == "C" {
                            material.color = .init(tint: UIColor(red: 0.8, green: 0.8, blue: 0.8, alpha: 1.0))
                            atomEntity.model?.materials = [material]
                        }
                        // 其他元素颜色保持不变
                    }
                    
                case .vanDerWaals:
                    // VDW模式已在createRealityKitModel和adjustVanDerWaalsScaling中设置
                    // 这里只需确保原子是可见的
                    atomEntity.isEnabled = true
                    // 不进行额外的缩放，因为已经使用了实际的VDW半径
                    continue
                }
                
                // 应用缩放（除了vanDerWaals模式）
                if displayMode != .vanDerWaals {
                    atomEntity.scale = [scaleFactor, scaleFactor, scaleFactor]
                }
                
                // 为空间填充模型应用更加紧凑的材质
                if displayMode == .spaceFilling || displayMode == .vanDerWaals {
                    if var material = atomEntity.model?.materials.first as? SimpleMaterial {
                        // 优化材质，提升视觉质量
                        material.roughness = .init(floatLiteral: 0.4)  // 降低粗糙度，从0.5降低到0.4，使表面更光滑
                        material.metallic = .init(floatLiteral: 0.12)  // 增加金属感，从0.08增加到0.12，提高高光效果
                        
                        // 提高所有原子的亮度和饱和度
                        var colorRGBA: SIMD4<Float>
                        
                        // 使用AtomElement的颜色或常量中的颜色
                        if displayMode == .vanDerWaals, let atomElement = AtomElement(string: element) {
                            let atomColor = atomElement.color
                            colorRGBA = SIMD4<Float>(atomColor.r, atomColor.g, atomColor.b, atomColor.a)
                        } else {
                            colorRGBA = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                        }
                        
                        // 增强所有原子的亮度
                        var finalColor = colorRGBA
                        
                        // 整体提高亮度因子
                        let brightnessBoost: Float = 1.4  // 从1.25增加到1.4
                        let saturationBoost: Float = 1.3  // 添加饱和度提升
                        
                        if element == "C" {
                            // 使碳原子颜色为灰色
                            finalColor = SIMD4<Float>(0.8, 0.8, 0.8, 1.0)
                        } else if element == "H" {
                            // 保持氢原子原来的白色，增强亮度
                            finalColor = SIMD4<Float>(1.0, 1.0, 1.0, 0.9)
                        } else if element == "O" {
                            // 为氧原子增加亮度和饱和度，使红色更鲜艳
                            finalColor = SIMD4<Float>(1.0, 0.1, 0.1, 1.0)
                        } else if element == "N" {
                            // 为氮原子增加亮度和饱和度，使蓝色更鲜艳
                            finalColor = SIMD4<Float>(0.1, 0.1, 1.0, 1.0)
                        } else if element == "S" {
                            // 增强硫元素的黄色
                            finalColor = SIMD4<Float>(1.0, 0.9, 0.0, 1.0)
                        } else if element == "P" {
                            // 增强磷元素的橙色
                            finalColor = SIMD4<Float>(1.0, 0.4, 0.0, 1.0)
                        } else if displayMode != .vanDerWaals {
                            // 其他原子也增加亮度和饱和度
                            // 应用亮度提升
                            finalColor.x = min(1.0, finalColor.x * brightnessBoost)
                            finalColor.y = min(1.0, finalColor.y * brightnessBoost)
                            finalColor.z = min(1.0, finalColor.z * brightnessBoost)
                            
                            // 增加饱和度（强化主色，降低其他色）
                            let maxComponent = max(max(finalColor.x, finalColor.y), finalColor.z)
                            if maxComponent > 0 {
                                if finalColor.x == maxComponent {
                                    finalColor.x = min(1.0, finalColor.x * saturationBoost)
                                    finalColor.y *= 0.8
                                    finalColor.z *= 0.8
                                } else if finalColor.y == maxComponent {
                                    finalColor.y = min(1.0, finalColor.y * saturationBoost)
                                    finalColor.x *= 0.8
                                    finalColor.z *= 0.8
                                } else {
                                    finalColor.z = min(1.0, finalColor.z * saturationBoost)
                                    finalColor.x *= 0.8
                                    finalColor.y *= 0.8
                                }
                            }
                        }
                        
                        material.color = .init(tint: UIColor(red: CGFloat(finalColor.x),
                                                          green: CGFloat(finalColor.y),
                                                          blue: CGFloat(finalColor.z),
                                                          alpha: CGFloat(finalColor.w)))
                        
                        atomEntity.model?.materials = [material]
                    }
                }
            }
        }
        
        // 键的显示由模式控制
        bondsEntity.isEnabled = (displayMode == .ballAndStick && showBonds) || (displayMode == .backbone && showBonds)
        
        // 如果是空间填充模型，应用简化的深度着色
        if displayMode == .spaceFilling || displayMode == .vanDerWaals {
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
        showBonds.toggle()
        
        // 在球棍模型下，暂时禁用键显示
        if displayMode == .ballAndStick {
            showBonds = false
            bondsEntity.isEnabled = false
            print("球棍模型：键显示已禁用")
        } else {
            bondsEntity.isEnabled = showBonds && (displayMode == .backbone)
        }
        
        objectWillChange.send()
    }
    
    // 测量相关函数
    func addMeasurementPoint(_ atomIndex: Int) {
        if measurementPoints.count >= 2 {
            clearMeasurement()
        }
        
        measurementPoints.append(atomIndex)
        
        if measurementPoints.count == 2 {
            createMeasurementLine()
        }
        
        objectWillChange.send()
    }
    
    func clearMeasurement() {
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
        let _ = length(end - start)
        
        // 创建一个简单的线条
        let lineRadius = Constants.measurementLineRadius
        let line = ModelEntity(mesh: .generateCylinder(height: length(end - start), radius: lineRadius))
        line.position = midpoint
        
        // 设置旋转
        if abs(direction.y) > 0.99 {
            line.orientation = simd_quatf(angle: direction.y > 0 ? 0 : .pi, axis: [1, 0, 0])
        } else {
            let rotationAxis = cross(SIMD3<Float>(0, 1, 0), direction)
            let rotationAngle = acos(direction.y)
            line.orientation = simd_quatf(angle: rotationAngle, axis: normalize(rotationAxis))
        }
        
        // 设置黄色材质
        var material = SimpleMaterial()
        material.color = .init(tint: .yellow)
        line.model?.materials = [material]
        
        measurementLines.append(line)
        rootEntity?.addChild(line)
    }
    
    // 原子选择相关函数
    func selectAtom(at index: Int) {
        if selectedAtoms.contains(index) {
            selectedAtoms.remove(index)
        } else {
            selectedAtoms.insert(index)
        }
        
        updateAtomSelection()
        objectWillChange.send()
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
        
        let center = (minBounds + maxBounds) / 2
        let size = maxBounds - minBounds
        let maxExtent = max(size.x, size.y, size.z)
        
        let scaleFactor = 0.8 / maxExtent // 缩放到最大尺寸为1
        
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
    }
    
    // MARK: - File Parsing
    private func parsePDBFile(_ pdbData: String) throws -> [PDBAtom] {
        var atoms: [PDBAtom] = []
        var elementCounts: [String: Int] = [:] // 用于记录每种元素的原子数量
        var oxygenTypes: [String: Int] = [:] // 专门跟踪不同类型的氧原子
        
        // 用于检测氧原子坐标重复
        var oxygenCoordinates: [(Float, Float, Float)] = []
        var duplicateOxygenCount = 0
        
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
                    
                    // 确保元素名不为空且有效
                    guard !element.isEmpty, Constants.atomColors[element.uppercased()] != nil else {
                        print("忽略无效元素: \(nameField) - \(elementField)")
                        continue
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
                        
                        let atom = PDBAtom(element: element, x: x / 10, y: y / 10, z: z / 10)
                        atoms.append(atom)
                        
                        // 更新元素计数
                        elementCounts[element, default: 0] += 1
                    }
                }
            }
        }
        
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
            materials: [SimpleMaterial(color: .lightGray, roughness: 0.3, isMetallic: false)]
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
        
        // 调整材质为稍微带一点金属感
        if var material = bondEntity.model?.materials.first as? SimpleMaterial {
            material.metallic = .init(floatLiteral: 0.1) // 添加轻微金属感
            bondEntity.model?.materials = [material]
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
        print("配置RealityView")
        
        // 清空现有内容并添加根实体
        content.entities.removeAll()
        
        if let rootEntity = rootEntity {
            // 添加根实体，这会包含所有已配置的原子和键
            content.add(rootEntity)
            print("成功添加根实体到RealityView")
        } else {
            print("警告：根实体为空，添加默认实体")
            let defaultEntity = Entity()
            defaultEntity.name = "DefaultEntity"
            content.add(defaultEntity)
        }
        
        // 添加增强的光照以提高视觉效果
        var lightEntity = Entity()
        
        // 创建强度更高的方向光源
        var directionalLight = DirectionalLightComponent(color: .white, intensity: 1500)  // 增加亮度
        lightEntity.components[DirectionalLightComponent.self] = directionalLight
        
        // 创建更多点光源，从不同角度照亮模型
        for i in 0..<4 {
            var pointLightEntity = Entity()
            var pointLight = PointLightComponent(color: .white, intensity: 800)  // 增强点光源强度
            pointLight.attenuationRadius = 30
            pointLightEntity.components[PointLightComponent.self] = pointLight
            
            // 将点光源放置在不同位置，形成一个包围模型的四面体
            switch i {
            case 0:
                pointLightEntity.position = [8, 8, 8]  // 右上前
            case 1:
                pointLightEntity.position = [-8, 8, 8] // 左上前
            case 2:
                pointLightEntity.position = [0, -8, 8] // 底部前
            case 3:
                pointLightEntity.position = [0, 4, -8] // 后方
            default:
                break
            }
            content.add(pointLightEntity)
        }
        
        // 创建额外的柔和填充光
        var fillLightEntity = Entity()
        var fillLight = DirectionalLightComponent(color: UIColor(red: 0.9, green: 0.9, blue: 1.0, alpha: 1.0), intensity: 400)
        fillLightEntity.look(at: [0, 0, 0], from: [0, -5, -5], relativeTo: nil)
        fillLightEntity.components[DirectionalLightComponent.self] = fillLight
        
        content.add(lightEntity)
        content.add(fillLightEntity)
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
                var baseColor: SIMD4<Float>
                if displayMode == .vanDerWaals, let atomElement = AtomElement(string: element) {
                    let atomColor = atomElement.color
                    baseColor = SIMD4<Float>(atomColor.r, atomColor.g, atomColor.b, atomColor.a)
                } else {
                    baseColor = Constants.atomColors[element] ?? SIMD4<Float>(0.8, 0.2, 0.8, 1.0)
                }
                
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
}

// MARK: - String Extensions
extension String {
    subscript (bounds: CountableClosedRange<Int>) -> String {
        let start = index(startIndex, offsetBy: bounds.lowerBound)
        let end = index(startIndex, offsetBy: bounds.upperBound)
        return String(self[start...end])
    }
}




