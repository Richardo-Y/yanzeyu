# VisionMol-Apple-VR（Protein3DViewer）

## 项目简介 / Introduction
**VisionMol-Apple-VR** 是一个基于 **visionOS**（兼容 iOS / macOS）的 3D 蛋白质可视化与交互应用。  
**VisionMol-Apple-VR** is a **visionOS-based (compatible with iOS/macOS)** 3D protein visualization and interaction app.  

应用支持加载 PDB（Protein Data Bank）文件，提供多种分子显示模式、测量与标注功能、窗口管理，以及基础的多人协作能力。  
The app supports loading PDB files, provides multiple visualization modes, measurement and annotation tools, window management, and basic collaboration features.  

---

## 核心功能 / Core Features
- **Open PDB File**：通过系统文件选择器导入 PDB 文件  
  **Open PDB File**: Import local PDB files via system file picker  
- **Sample PDB File**：内置 4 个示例（1BNA, 1CRN, 1STP, 2PTC）  
  **Sample PDB File**: 4 sample PDB files included (1BNA, 1CRN, 1STP, 2PTC)  
- **多种显示模式**：球棍模型、线框模型等  
  **Visualization Modes**: Ball-stick model, wireframe model, etc.  
- **化学键显示**：支持开关化学键显示  
  **Bond Display**: Toggle bond visibility  
- **测量工具**：选择原子并测量原子间距离  
  **Measurement Tool**: Select atoms and measure distances between atoms  
- **标注与交互**：记录和共享分子结构标注  
  **Annotation & Interaction**: Record and share molecular structure annotations  
- **多窗口与刷新**：加载后自动打开 3D 窗口  
  **Multi-window & Refresh**: Auto-open 3D window after loading  
- **性能模式**：低质量渲染模式提升运行流畅度  
  **Performance Mode**: Low-quality rendering mode for faster performance  
- **协作功能**：通过 MultipeerConnectivity 框架共享分子模型状态  
  **Collaboration**: Share molecular model state via MultipeerConnectivity framework  

---

## 平台与技术 / Platforms & Tech
- **平台**：visionOS 2、iOS 18、macOS 15  
  **Platforms**: visionOS 2, iOS 18, macOS 15  
- **技术栈**：SwiftUI, RealityKit, Swift Concurrency, MultipeerConnectivity, SwiftPM  
  **Tech stack**: SwiftUI, RealityKit, Swift Concurrency, MultipeerConnectivity, SwiftPM  
- **PDB 解析**：`Protein3DViewer/Protein/PDBParser.swift`  
  **PDB Parsing**: `Protein3DViewer/Protein/PDBParser.swift`  

---

## 目录结构 / Project Structure
- `Protein3DViewer/` 应用与核心逻辑  
  `Protein3DViewer/` App logic (SwiftUI, AppModel, Views, Collaboration)  
- `AppModel.swift` 全局状态与显示控制  
  `AppModel.swift` Global state and display control  
- `ControlPanelView.swift` 控制面板  
  `ControlPanelView.swift` Control panel  
- `SamplePDBPickerView.swift` 示例文件选择  
  `SamplePDBPickerView.swift` Sample file picker  
- `Protein/` 分子与 PDB 相关逻辑  
  `Protein/` Protein & PDB parsing logic  
- `PDBFile/` 示例 PDB 文件目录  
  `PDBFile/` Sample PDB directory (1BNA, 1CRN, 1STP, 2PTC)  
- `RealityKitContent/` 3D 内容  
  `RealityKitContent/` RealityKit content  
- `Package.swift` SwiftPM 配置  
  `Package.swift` SwiftPM config  

---

## 快速开始 / Quick Start
1. 使用 Xcode 打开工程并选择目标设备（visionOS / iOS / macOS）  
   Open the project in Xcode and select a target device (visionOS / iOS / macOS).  
2. 构建并运行  
   Build and run.  
3. 在应用控制面板中：  
   In the app Control Panel:  
   - 点击 **Sample PDB File** → 选择示例文件  
     Tap **Sample PDB File** → Select a sample file  
   - 或点击 **Open PDB File** → 导入本地 `.pdb` 文件  
     Or tap **Open PDB File** → Import a local `.pdb` file  
4. 加载完成后，应用会自动打开 3D 模型窗口  
   Once loaded, the app will auto-open the 3D model window.  

---

## 🔑 审核指引 / App Review Testing Notes
为便于 App Store 审核，本应用已内置 4 个示例 PDB 文件：  
For App Store Review, 4 sample PDB files are included: **1BNA, 1CRN, 1STP, 2PTC**.  

测试步骤 / Steps to test:  
1. 打开应用 → 进入控制面板  
   Open the app → Go to **Control Panel**  
2. 点击 **Sample PDB File**  
   Tap **Sample PDB File**  
3. 选择一个示例文件（如 1CRN）  
   Select one of the samples (e.g. 1CRN)  
4. 分子会以 3D 模型显示，支持：  
   The molecule will be displayed in 3D. You can:  
   - 切换显示模式 / Switch visualization modes  
   - 开关化学键显示 / Toggle bond display  
   - 使用测量工具 / Use the measurement tool  
   - 添加标注 / Add annotations  

⚠️ 所有示例文件均小于 10KB，确保加载快速流畅。  
⚠️ All sample files are under 10KB, ensuring quick and smooth loading.  

---

## 使用提示 / Usage Tips
- 加载模型后，可在控制面板切换显示模式、开关化学键显示  
  After loading, use the Control Panel to switch visualization modes and toggle bond display.  
- 测量功能：点击原子即可标记测量点并显示原子间距离  
  Measurement: tap atoms to mark measurement points and display distances between atoms.  
- 协作功能需要网络连接与相应权限支持  
  Collaboration requires network connection and appropriate permission support.  

---

## 支持与反馈 / Support & Feedback
- **支持网址 / Support URL**: https://github.com/hanohano111/VisionMol-Apple-VR  
- **联系邮箱 / Contact Email**: `dev@visionmol.com`  
- **反馈与 Bug / Feedback & Bugs**: [GitHub Issues](https://github.com/hanohano111/VisionMol-Apple-VR/issues)  

---

## 构建与资源 / Build & Resources
- 项目使用 SwiftPM 管理依赖与资源  
  Project managed via SwiftPM  
- `Package.swift` 使用 `resources: [.process("PDBFile")]` 打包示例文件  
  `Package.swift` packs samples via `resources: [.process("PDBFile")]`  
- 资源加载：SwiftPM 环境使用 `Bundle.module`，App 环境使用 `Bundle.main`  
  Resource loading mechanism: `Bundle.module` (SwiftPM) → `Bundle.main` (App)  

---

## 致谢与许可 / Acknowledgements & License
- PDB 文件格式由 **RCSB PDB** (Research Collaboratory for Structural Bioinformatics Protein Data Bank) 维护；示例文件仅用于演示与测试  
  PDB format maintained by **RCSB PDB** (Research Collaboratory for Structural Bioinformatics Protein Data Bank); sample files for demonstration and testing purposes only  
- 许可证请参考根目录下的 `LICENSE` 文件  
  License available in the root `LICENSE` file
