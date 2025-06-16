//
//  ProteinModelData.swift
//  Protein3DViewer
//
//  Created by 123 on 2025/4/16.
//

import SwiftUI
import RealityKit
import Foundation

// 模型数据结构
class ProteinModelData: ObservableObject, Identifiable {
    let id: UUID = UUID()
    let proteinViewer: ProteinViewer
    
    // 蛋白质分子信息
    @Published var name: String = "未知蛋白质"
    @Published var atomCount: Int = 0
    @Published var molecularWeight: Double = 0.0
    @Published var sequence: String = "未获取序列"
    @Published var pdbData: Data? = nil
    
    init(proteinViewer: ProteinViewer) {
        self.proteinViewer = proteinViewer
    }
    
    // 更新蛋白质信息
    func updateProteinInfo(name: String? = nil, atomCount: Int? = nil, molecularWeight: Double? = nil, sequence: String? = nil) {
        if let name = name {
            self.name = name
        }
        
        if let atomCount = atomCount {
            self.atomCount = atomCount
        }
        
        if let molecularWeight = molecularWeight {
            self.molecularWeight = molecularWeight
        }
        
        if let sequence = sequence {
            self.sequence = sequence
        }
    }
    
    // 从新的模型数据更新
    func updateFrom(_ newData: ModelData) {
        // 更新基本信息
        updateProteinInfo(
            name: newData.name,
            atomCount: newData.atomCount,
            molecularWeight: newData.molecularWeight,
            sequence: newData.sequence
        )
        
        // 更新PDB数据
        if let pdbData = newData.pdbData {
            self.pdbData = pdbData
        }
        
        // 异步更新蛋白质查看器
        Task {
            await proteinViewer.updateFromModelData(newData)
        }
    }
    
    private func createProteinSurface() async {
    }
} 