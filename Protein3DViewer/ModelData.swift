import Foundation
import RealityKit
import simd

// 模型数据结构
struct ModelData: Codable {
    var name: String
    var atomCount: Int
    var molecularWeight: Double
    var sequence: String
    var pdbData: Data?
    var displayMode: ProteinViewer.DisplayMode?
    var showBonds: Bool?
    var atoms: [AtomData]?
    
    // 原子数据结构
    struct AtomData: Codable {
        let element: String
        let position: SIMD3<Float>
        let index: Int
    }
}

// 扩展 SIMD3 以支持 Codable
extension SIMD3: Codable where Scalar == Float {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let array = try container.decode([Float].self)
        guard array.count == 3 else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected array of 3 elements"
            )
        }
        self.init(array[0], array[1], array[2])
    }
    
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode([x, y, z])
    }
} 