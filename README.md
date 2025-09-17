# VisionMol-Apple-VR（Protein3DViewer）

## 简介 / Introduction
**VisionMol-Apple-VR** 是一个基于 **visionOS**（兼容 iOS / macOS）的 3D 蛋白质可视化与交互应用。  
This project is a **visionOS-based (compatible with iOS/macOS)** 3D protein visualization and interaction app.  

应用支持加载 PDB（Protein Data Bank）文件，提供多种分子显示模式、测量与标注功能、窗口管理，以及基础的多人协作能力。  
The app supports loading PDB files, provides multiple visualization modes, measurement and annotation tools, window management, and basic collaboration features.  

---

## 核心功能 / Core Features
- **Open PDB File**: 从本地导入 PDB 文件 / Import local PDB files  
- **Sample PDB File**: 内置 4 个示例文件（1BNA, 1CRN, 1STP, 2PTC） / 4 sample PDB files included  
- **多种显示模式 / Display Modes**: 球棍、线框等切换 / Switch between ball-stick, wireframe, etc.  
- **化学键显示 / Bond Display**: 可开关化学键显示 / Toggle bond visibility  
- **测量工具 / Measurement Tool**: 选择原子并测量距离 / Select atoms and measure distances  
- **标注与交互 / Annotation & Interaction**: 记录和共享标注 / Record and share annotations  
- **多窗口与刷新 / Multi-window & Refresh**: 自动打开模型窗口 / Auto-open 3D window after loading  
- **性能模式 / Performance Mode**: 降低渲染质量以提升性能 / Low-quality mode for faster rendering  
- **协作功能 / Collaboration**: 使用 MultipeerConnectivity 共享模型状态 / Share model state via MultipeerConnectivity  

---

## 平台与技术 / Platforms & Tech
- **Platforms**: visionOS 2, iOS 18, macOS 15  
- **Tech stack**: SwiftUI, RealityKit, Swift Concurrency, MultipeerConnectivity, SwiftPM  
- **PDB Parsing**: `Protein3DViewer/Protein/PDBParser.swift`  

---

## 目录结构 / Project Structure
- `Protein3DViewer/` 应用与核心逻辑 / App logic (SwiftUI, AppModel, Views, Collaboration)  
- `AppModel.swift` 全局状态与显示控制 / Global state and display control  
- `ControlPanelView.swift` 控制面板 / Control panel  
- `SamplePDBPickerView.swift` 示例文件选择 / Sample file picker  
- `Protein/` 分子与 PDB 相关逻辑 / Protein & PDB parsing logic  
- `PDBFile/` 示例 PDB 文件目录 / Sample PDB directory (1BNA, 1CRN, 1STP, 2PTC)  
- `RealityKitContent/` 3D 内容 / RealityKit content  
- `Package.swift` SwiftPM 配置 / SwiftPM config  

---

## 快速开始 / Quick Start
1. 使用 Xcode 打开工程并选择目标设备（visionOS / Simulator / iOS / macOS）  
   Open in Xcode, select target device (visionOS / Simulator / iOS / macOS).  
2. 构建并运行 / Build and run.  
3. 在控制面板中 / In the Control Panel:  
   - 点击 **Sample PDB File** → 选择一个示例文件 / Tap **Sample PDB File** → Select a sample  
   - 或点击 **Open PDB File** → 导入本地 `.pdb` 文件 / Or tap **Open PDB File** → Import `.pdb`  
4. 加载后模型会自动打开在 3D 窗口 / Loaded models auto-open in a 3D window.  

---

## 🔑 App Review Testing Notes
For App Store Review:  

1. Open the app → Go to **Control Panel**  
2. Tap **Sample PDB File**  
3. Select one of the included examples: **1BNA, 1CRN, 1STP, 2PTC**  
4. The molecule will be displayed in 3D. You can:  
   - Switch visualization modes  
   - Toggle bond display  
   - Use the measurement tool  
   - Add annotations  

⚠️ All sample files are small (<10KB), ensuring quick loading during review.  

---

## 使用提示 / Usage Tips
- 加载模型后，可切换显示模式、开关化学键 / Switch modes, toggle bonds  
- 测量功能：点击原子标记测量点并显示距离 / Measurement: tap atoms to record distances  
- 协作功能需要网络和权限 / Collaboration requires network & permissions  

---

## 支持与反馈 / Support & Feedback
- **Support URL**: [Your Support URL]  
- **Contact Email**: your_email@example.com  
- **Feedback & Bugs**: [GitHub Issues](https://github.com/hanohano111/vis1/issues)  

---

## 构建与资源 / Build & Resources
- 使用 SwiftPM 管理依赖与资源 / Managed via SwiftPM  
- `Package.swift` 使用 `resources: [.process("PDBFile")]` 打包示例 / Packaged with `.process("PDBFile")`  
- SwiftPM 环境使用 `Bundle.module`，App 环境使用 `Bundle.main` / Resource loading fallback handled  

---

## 致谢与许可 / Acknowledgements & License
- PDB 格式由 **RCSB PDB** 维护；示例文件仅用于演示与测试  
- License 请参考根目录下 `LICENSE` 文件  

---
