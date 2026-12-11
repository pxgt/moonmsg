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

### 读取只有 RTF 正文的邮件

用同一虚拟环境生成没有纯文本、没有 HTML 的普通邮件。输入和导出目录须使用新名称。

```sh
python tools/rtf_cases.py samples-generated/rtf-only.msg
moon run cmd/moonmsg --target js -- inspect samples-generated/rtf-only.msg
moon run examples/index --target js -- samples-generated/rtf-only.msg
moon run cmd/moonmsg --target js -- extract samples-generated/rtf-only.msg samples-generated/rtf-export
```

`mail.rtf_text` 和索引的 `body` 应有两行，第一行为 `First bold`，第二行为 `Café 你好`。导出目录的 `body.rtf` 与压缩前的字节一致。库调用方从 `Message.rtf` 取得这些字节；`Envelope.text` 和 `Envelope.html` 继续表示原生纯文本与 HTML。若 RTF 排版解析出现错误或超出预览限制，仍可导出原文，此时缺少 `rtf_text`。损坏的压缩流报错。检索预览处理正文分组、段落、Unicode 与其备用字符、消息中 RTF 声明的 ANSI 代码页及十六进制转义，跳过隐藏文字、字体表、图片与二进制区段。版面保真读取使用导出的 RTF 原文。压缩协议的固定字典见 [来源声明](NOTICE.md) 和 [MS-OXRTFCP 15.0](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxrtfcp/65dfe2df-1b69-43fc-8ebd-21819a7463fb)。

另可执行 `python tools/check_public_rtf.py js`。脚本临时下载固定版本的 [Apache POI Outlook 3.0 样本](https://github.com/apache/poi/blob/9af0ab6b9eadf71f7a3f1ea1a8877d286f112e1c/test-data/hsmf/outlook_30_msg.msg)，核对原件摘要，再与独立读取器取得的 25,200 字节 RTF 正文比较。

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

### 十二月最终兼容目标

本期实现微软 **MS-OXMSG 修订版 18.0（2025-05-20）中普通邮件的只读流程**，底层按照 **MS-CFB 修订版 13.0（2026-10-26）** 读取 v3/v4 容器。交付对象是 `IPM.Note` 邮件及嵌套转发邮件。其他 Outlook 项目类型（联系人、约会、任务）、MSG 写回和界面渲染均在本期范围之外。[MS-OXMSG 修订记录](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/b046868c-9fbf-41ae-9ffb-8de2bd4eec82) · [MS-CFB 修订记录](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/53989ce4-7b05-4f8d-829b-d08d6148375b)

| 月底交付项 | 评审可观察的结果 | 当前进度 |
| --- | --- | --- |
| Unicode 和旧编码邮件 | 解码主题、地址、显示名、纯文本及附件名。String8 覆盖 US-ASCII（20127）、Windows-1250 至 1258、932、936、949、950、54936 和 65001。收件人和附件继承邮件代码页。显式未知代码页报错。 | 已实现，16 个代码页用 Python 编码的非 ASCII 字符独立对照。 |
| 纯文本及 HTML | `text` 和 `html` 分别保留原文。纯 HTML 邮件返回完整标记，双正文同时保留。支持 0x1013 的二进制、Unicode 和 String8 表示。 | 已实现。可运行 `python tools/verify.py js`，或将目标换为 `native`。 |
| RTF 正文 | 按 MS-OXRTFCP 15.0 解开 0x1009 的 LZFu 压缩及 MELA 原样封装，公开 API 返回原始 RTF 字节，CLI 可导出 body.rtf。RTF 单正文可索引，多种正文并存时各自保留。 | 已实现。用独立压缩器构造输入，对照原始字节和含中文的可见正文。 |
| 普通附件和嵌套转发 | 同名文件独立导出，长度和 SHA-256 可复核。转发邮件须能读取内层主题、正文与附件，并按层级区分同名文件。 | 普通附件已验证。嵌套邮件为本期必交，目前遇到该方法会报错。 |
| 容器与错误 | v3/v4、常规和小扇区、外部 DIFAT 各有独立样本；盘点遇损坏项记录路径及原因，继续处理下一封。 | v3、大小流边界及错误后的继续处理已验证。v4、外部 DIFAT 的独立样本待补。 |

String8 读取消息代码页（0x3FFD）。缺省或为零时使用调用方的 `fallback_codepage`，默认 1252。二进制 HTML 依次按 BOM、Internet 代码页（0x3FDE）、消息代码页处理，以原文字符串交给调用方。支持列表内的多字节编码依照 WHATWG 解码表处理。输入限额为 128 MiB 和 65,536 个目录项。[消息代码页](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxprops/9199035b-d1c6-4404-9418-c971ead604c2) · [HTML 正文字段](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxprops/dce33134-255b-40f2-8b14-dba534fc298c)

字符集转换依赖 [LL728/moon_encoding 0.2.0](https://mooncakes.io/docs/LL728/moon_encoding@0.2.0)（Apache-2.0）。独立测试使用 Python 标准编码器构造预期字节，由 Aspose.Email FOSS 写入合成 MSG；公开仓库中只包含样本配方。

解析代码按微软公开的 [MS-OXMSG](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/) 和 [MS-CFB](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/) 编写。输入邮件、地址和附件内容由本仓库脚本合成。测试时从 PyPI 安装 [msgforge](https://pypi.org/project/msgforge/1.0.0/) 和 [Aspose.Email FOSS](https://pypi.org/project/aspose-email-foss/26.3/)。仓库提供生成配方与测试，不分发第三方邮件或工具二进制。文件 I/O 与摘要使用包管理器依赖 `moonbitlang/x`。许可证见 [LICENSE](LICENSE)。
