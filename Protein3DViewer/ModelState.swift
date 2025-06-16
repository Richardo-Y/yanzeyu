import Foundation
import simd
import UIKit
struct CodableMatrix4x4: Codable {
    var matrix: simd_float4x4
    init(_ matrix: simd_float4x4) { self.matrix = matrix }
    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var elements = [Float]()
        while !container.isAtEnd { elements.append(try container.decode(Float.self)) }
        guard elements.count == 16 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected 16 elements for simd_float4x4")
        }
        self.matrix = simd_float4x4(rows: [
            SIMD4<Float>(elements[0], elements[1], elements[2], elements[3]),
            SIMD4<Float>(elements[4], elements[5], elements[6], elements[7]),
            SIMD4<Float>(elements[8], elements[9], elements[10], elements[11]),
            SIMD4<Float>(elements[12], elements[13], elements[14], elements[15])
        ])
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        for row in 0..<4 { for col in 0..<4 { try container.encode(matrix[row][col]) } }
    }
}

struct CodableVector3: Codable {
    var vector: simd_float3
    init(_ vector: simd_float3) { self.vector = vector }
    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        let x = try container.decode(Float.self)
        let y = try container.decode(Float.self)
        let z = try container.decode(Float.self)
        self.vector = simd_float3(x, y, z)
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(vector.x)
        try container.encode(vector.y)
        try container.encode(vector.z)
    }
}

struct ProteinModelState: Codable {
    // 模型数据
    var modelData: Data?
    
    // 变换和缩放
    var transform: CodableMatrix4x4
    var scale: CodableVector3
    
    // 显示设置
    var displayMode: String
    var showBonds: Bool
    
    // 选中的原子
    var selectedAtoms: [Int]
    
    // 当前模型名称
    var currentModel: String?
    
    // 注释
    var annotations: [Annotation]
    
    // 测量点
    var measurementPoints: [Int]
    
    // 自定义颜色
    var customColors: [Int: ColorData]
    
    // 初始化方法
    init(modelData: Data? = nil,
         transform: simd_float4x4 = simd_float4x4(1.0),
         scale: simd_float3 = simd_float3(1.0),
         displayMode: String = "ballAndStick",
         showBonds: Bool = true,
         selectedAtoms: [Int] = [],
         currentModel: String? = nil,
         annotations: [Annotation] = [],
         measurementPoints: [Int] = [],
         customColors: [Int: ColorData] = [:]) {
        self.modelData = modelData
        self.transform = CodableMatrix4x4(transform)
        self.scale = CodableVector3(scale)
        self.displayMode = displayMode
        self.showBonds = showBonds
        self.selectedAtoms = selectedAtoms
        self.currentModel = currentModel
        self.annotations = annotations
        self.measurementPoints = measurementPoints
        self.customColors = customColors
    }
}

// 颜色数据结构
struct ColorData: Codable {
    var red: Float
    var green: Float
    var blue: Float
    var alpha: Float
    
    init(red: Float, green: Float, blue: Float, alpha: Float = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
    
    init(color: UIColor) {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        self.red = Float(red)
        self.green = Float(green)
        self.blue = Float(blue)
        self.alpha = Float(alpha)
    }
    
    var uiColor: UIColor {
        UIColor(red: CGFloat(red),
                green: CGFloat(green),
                blue: CGFloat(blue),
                alpha: CGFloat(alpha))
    }
}

// 注释数据结构
struct Annotation: Codable {
    var position: CodableVector3
    var text: String
    var color: ColorData
    
    init(position: simd_float3, text: String, color: UIColor) {
        self.position = CodableVector3(position)
        self.text = text
        self.color = ColorData(color: color)
    }
} 
