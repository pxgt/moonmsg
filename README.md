# MoonMSG

MoonMSG 是一个读取二进制 Outlook `.msg` 邮件的 MoonBit 库，附带命令行。可以提取正文给文档系统建立索引，逐字节导出工单附件，或为一批归档邮件生成清单。运行时无需 Outlook、Python 或网络。

## 第一次运行

安装 [MoonBit](https://www.moonbitlang.com/download) 和 Node.js。以下命令在仓库根目录执行。Python 3.12 或 3.13 仅用于生成合成邮件及独立对照测试，建议在虚拟环境中安装依赖。

```sh
git clone https://github.com/pxgt/moonmsg.git
cd moonmsg
moon update
python -m pip install -r tools/requirements.txt
python tools/sample.py samples-generated
moon run cmd/moonmsg --target js -- inspect samples-generated/invoice.msg
```

第一封邮件的主题应为 `Invoice 复核`，收件人是 `desk@example.test`，抄送是 `archive@example.test`。正文为 `Check two attachments: 甲 and 乙.`。两个附件原名均为 `report.csv`，内容各为 13 字节。

### 给文档检索系统建立索引

```sh
moon run examples/index --target js -- samples-generated/invoice.msg
```

该示例从独立包导入公开的 `parse(Bytes)`，生成含标题、正文和收件人的 JSON。使用者可以将记录送给自己的索引器。[示例源码](examples/index/main.mbt)

### 导出一张工单的全部附件

```sh
moon run cmd/moonmsg --target js -- extract samples-generated/invoice.msg samples-generated/export
```

新目录中的 `manifest.json` 记录原文件名、导出名、长度和 SHA-256。两个文件分别保存为 `part-0.bin` 与 `part-1.bin`，摘要分别以 `f5d1644acbdd` 和 `de71a67d3090` 开头。每次导出需要一个新目录，父目录须存在。文件名中的目录分隔符只作为清单里的数据保存。

### 盘点含损坏文件的邮件档案

```sh
moon run cmd/moonmsg --target js -- inventory README.md samples-generated/invoice.msg
```

这里有意用 README 作无效输入。输出是按参数顺序排列的 JSON 数组，第一项包含路径与错误，第二项包含完整邮件清单。出现失败项时进程以非零状态退出。全部输入有效时退出码为零。

## 独立核对

```sh
moon check --target js
moon build --target js
moon test --target js
python tools/verify.py js
```

在有 C 工具链的环境里可将上述目标替换为 `native`。Windows Native 使用 Visual Studio x64 开发者命令提示符。检查脚本用 msgforge 和 Aspose.Email FOSS 分别生成 MSG，用独立读取器、原始明文字段和 Python 标准库的 SHA-256 核对输出，覆盖两个同名附件、4095/4096 字节分界、空附件、密送、嵌套附件拒绝、二次导出及批量盘点。线上运行记录见 [GitHub Actions](https://github.com/pxgt/moonmsg/actions)。

## 支持范围与来源

支持 CFB v3/v4 的常规扇区与小扇区、Unicode 的 `IPM.Note` 邮件、纯文本正文，以及以文件字节存储的附件。没有纯文本字段时，可查看 `has_html` 和 `has_rtf`。初版不还原 HTML 或 RTF 正文；遇到读取范围内的旧编码字段、嵌入式邮件或非文件附件会报告错误。输入上限为 128 MiB 和 65,536 个目录项。CFB v4 和外部 DIFAT 的兼容性仍缺少独立生产者样本，当前独立套件不能据此证明对所有 Outlook 版本的兼容性。

解析代码按微软公开的 [MS-OXMSG](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/) 和 [MS-CFB](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/) 编写。输入邮件、地址和附件内容由本仓库脚本合成。测试时从 PyPI 安装 [msgforge](https://pypi.org/project/msgforge/1.0.0/) 和 [Aspose.Email FOSS](https://pypi.org/project/aspose-email-foss/26.3/)。仓库提供生成配方与测试，不分发第三方邮件或工具二进制。文件 I/O 与摘要使用包管理器依赖 `moonbitlang/x`。许可证见 [LICENSE](LICENSE)。
