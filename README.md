# 星际探索 · Star Drifter

一款使用 Godot 4.6.1 开发的太空探索游戏。

## 当前状态

- 当前源码版本：0.16.0 开发快照
- 最近记录的 Windows 验收版本：0.15.0
- 当前阶段：M2 自由航行开发

## 运行工程

1. 使用 Godot 4.6.1 打开 `newg/project.godot`。
2. 主场景为 `res://main.tscn`。
3. 按 F6 运行当前场景，或按 F5 运行项目。

## 目录说明

- `newg/`：Godot 工程、GDScript 源码、美术与测试
- `docs/ai/`：迭代看板和阶段任务卡
- `qa/`：存档兼容测试样本
- `tools/`：回归、迁移和 Windows 导出脚本
- `output/`：开发计划等文档
- `build/previews/`：已验收的界面预览

## 构建产物

Windows、Android 包和完整 QA 记录不进入 Git 历史，将通过 GitHub Releases 或独立证据目录发布。

## 测试

具体回归命令见 `docs/ai/迭代看板.md`。