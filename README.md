### 项目介绍｜VisionMol-Apple-VR（Protein3DViewer）

VisionMol-Apple-VR 是一个基于 visionOS（兼容 iOS/macOS）的 3D 蛋白质可视化与交互应用。项目支持加载 PDB（Protein Data Bank）文件，提供多种分子显示模式、测量与标注功能、窗口管理，以及基础的多人协作能力，适合教学演示、科研展示和交互式观察分子结构。

---

### 核心功能
- **Open PDB File**: 通过系统文件选择器导入本地 PDB 文件。
- **Sample PDB File**: 内置 4 个示例（1BNA、1CRN、1STP、2PTC），新用户可一键加载体验显示效果。
- **多种显示模式**: 在球棍等显示模式之间切换，适配不同的观察需求。
- **化学键显示**: 支持开启/关闭键显示以突出结构特征。
- **测量工具**: 在 3D 场景中选择原子并测量距离，便于结构分析。
- **标注与交互**: 记录模型标注、选中状态，便于讲解与协作。
- **多窗口/自动打开**: 加载成功后可自动打开 3D 模型窗口，并支持刷新。
- **性能模式**: 低质量模式可提升渲染性能，在设备性能受限时保持流畅。
- **基础协作**: 通过 MultipeerConnectivity 共享模型状态（名称、选中原子、标注、变换信息等）。

---

### 平台与技术
- **平台**: visionOS 2、iOS 18、macOS 15（以 `Package.swift` 为准）
- **技术栈**: SwiftUI、RealityKit、Swift Concurrency、MultipeerConnectivity、SwiftPM
- **PDB 解析**: 参见 `Protein3DViewer/Protein/PDBParser.swift`

---

### 目录结构（关键部分）
- `Protein3DViewer/` 应用与核心逻辑（SwiftUI、AppModel、视图、协作等）
  - `AppModel.swift` 全局状态与加载/显示控制
  - `ControlPanelView.swift` 控制面板（打开文件、示例、刷新、协作入口等）
  - `SamplePDBPickerView.swift` 示例 PDB 列表选择
  - `Protein/` 分子与 PDB 相关逻辑（含 `PDBParser.swift`）
- `PDBFile/` 示例 PDB 文件目录（1BNA/1CRN/1STP/2PTC）
- `RealityKitContent/` RealityKit 相关内容（通过本地包引入）
- `Package.swift` SwiftPM 配置（含资源打包）

---

### 快速开始
1) 使用 Xcode 打开工程并选择目标设备（visionOS 设备或 Simulator，或 iOS/macOS 目标）。
2) 构建并运行。
3) 在应用的控制面板中：
   - 点击 **Sample PDB File** 选择并加载示例
   - 或点击 **Open PDB File** 从本地导入 `.pdb` 文件
4) 加载完成后，应用会自动打开 3D 模型窗口（如未开启，可通过“Refresh Window”刷新）。

> 若在非 SwiftPM 打包路径运行（直接 App Target），请确保 `PDBFile` 被拷入 App Bundle（Xcode -> Target -> Build Phases -> Copy Bundle Resources）。

---

### 使用提示
- 模型加载后，可在控制面板切换显示模式、开关化学键。
- 开启测量后，点击原子可记录测量点并显示距离。
- 协作功能需网络和权限支持；设备间可通过 MultipeerConnectivity 共享模型状态。

---

### 构建与资源
- 项目通过 SwiftPM 管理依赖与资源：
  - `Package.swift` 中使用 `resources: [.process("PDBFile")]` 打包示例。
  - 代码在 SwiftPM 环境使用 `Bundle.module`，在 App 环境使用 `Bundle.main` 回落查找资源。
- 若重命名资源文件夹或模块名，请同步更新 `Package.swift` 与 `AppModel.listSamplePDBURLs()` 内的子目录名与导入路径。

---

### 致谢与许可
- PDB 文件格式归属于 RCSB PDB 生态；示例文件用于演示与测试。
- 许可协议（如有）请在根目录添加或更新 `LICENSE` 文件。

---

### 反馈与贡献
- 欢迎提出 Issue 或 PR 来改进解析、渲染、交互性能与协作体验。
- 如果需要为你的组织定制构建、重命名应用或扩展功能（轨迹渲染、选择集管理、体渲染等），可以在 Issue 中说明需求。

