# 回收站使用说明

## 基本命令

### rmv - 移动文件到回收站
```bash
rmv [-f] file1 [file2 ...]

- -f : 强制模式，删除目录时不进行确认
- 支持通配符匹配，如 rmv *.txt
- 支持同时删除多个文件/目录
- 默认删除目录时会提示确认
- 不允许删除根目录和一级目录
好的，我来补充完整 README.md 文件：

```markdown:/Users/lanyu/command/recyclebin/README.md
# 回收站使用说明

## 基本命令

### rmv - 移动文件到回收站
```bash
rmv [-f] file1 [file2 ...]
```
- `-f`: 强制模式，删除目录时不进行确认
- 支持通配符匹配，如 `rmv *.txt`
- 支持同时删除多个文件/目录
- 默认删除目录时会提示确认
- 不允许删除根目录和一级目录
- 示例：
  ```bash
  rmv file.txt                # 删除单个文件
  rmv -f directory           # 强制删除目录
  rmv *.jpg                  # 删除所有 jpg 文件
  rmv file1.txt file2.txt   # 删除多个文件
  ```

### lsbin - 查看回收站
```bash
lsbin [-s field] [-o order]
```
- `-s, --sort`: 排序字段
  - `time`: 删除时间（默认）
  - `size`: 文件大小
  - `path`: 原始路径
- `-o, --order`: 排序方向
  - `desc`: 降序（默认）
  - `asc`: 升序
- 示例：
  ```bash
  lsbin                      # 默认显示（按时间降序）
  lsbin -s size             # 按文件大小排序
  lsbin -s path -o asc      # 按路径升序排序
  ```

### rbin - 恢复文件
```bash
rbin <编号>
```
- 根据编号恢复文件
- 当目标位置存在同名文件时：
  - 文件：可选择替换(r)/保留两者(k)/跳过(s)
  - 目录：可选择保留两者/跳过
- 自动显示更新后的回收站列表
- 示例：
  ```bash
  rbin 1    # 恢复编号为1的文件
  ```

### clear - 清理回收站
```bash
clear <编号 | -all>
```
- 支持清理指定文件或清空回收站
- 执行前需要确认
- `-all`: 清空整个回收站
- 示例：
  ```bash
  clear 1     # 清理编号为1的文件
  clear -all  # 清空整个回收站
  ```

### undo - 撤销操作
```bash
undo
```
- 撤销最近一次批量操作
- 显示将要撤销的操作列表
- 支持撤销删除和恢复操作
- 按照操作的相反顺序执行
- 示例：
  ```bash
  undo    # 撤销最近一次操作
  ```

## 目录结构
```
~/.recyclebin/          # 回收站主目录
├── .subindex           # 索引文件，记录文件信息
└── .history            # 操作历史记录，用于撤销功能
```