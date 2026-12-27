# MoonMSG

MoonMSG 是一个读取二进制 Outlook `.msg` 邮件的 MoonBit 库，附带命令行。可以提取正文给文档系统建立索引，逐字节导出工单附件，或为一批归档邮件生成清单。运行时无需 Outlook、Python 或网络。

**0.2.3**　[源码](https://github.com/pxgt/moonmsg) · [Mooncakes](https://mooncakes.io/docs/Xpeng/moonmsg@0.2.3) · [实际 ZIP](https://download.mooncakes.io/user/Xpeng/moonmsg/0.2.3.zip) · [变更说明](CHANGELOG.md)

## 第一次运行

使用 [MoonBit](https://www.moonbitlang.com/download) 和 Node.js 24。运行 `moon version --all`，确认 `moonc` 为 1.0.0-rc3 或更高版本。CI 测试官方默认渠道和固定的 `1.0.0-rc3+59b6157b9`，在 Linux 可将该版本作为参数传给[官方安装脚本](https://cli.moonbitlang.com/install/unix.sh)。解压发布包后可跳过克隆，在 moon.mod 所在目录运行以下命令。

MoonBit 实现邮件解析、正文解码、附件提取和索引。Native 通过一个 C 函数创建目录。仅在生成示例邮件和独立验证时才需要 Python 3.12 或 3.13，建议使用虚拟环境。GitHub 语言统计排除了 `tools/check_*.py` 和 `tools/verify.py`，这些脚本随仓库提供并由 CI 执行。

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

`mail.rtf_text` 和索引的 `body` 应有两行，第一行为 `First bold`，第二行为 `Café 你好`。导出目录的 `body.rtf` 与压缩前的字节一致。库调用方从 `Message.rtf` 取得这些字节；`Envelope.text` 和 `Envelope.html` 继续表示原生纯文本与 HTML。若 RTF 排版解析出现错误或超出预览限制，仍可导出原文，此时缺少 `rtf_text`。损坏的压缩流报错。检索预览处理正文分组、段落、Unicode 与其备用字符、代码页及十六进制转义。隐藏文字、字体名称、图片与二进制区段不会进入索引。版面保真读取使用导出的 RTF 原文。压缩协议的固定字典见 [来源声明](NOTICE.md) 和 [MS-OXRTFCP 15.0](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxrtfcp/65dfe2df-1b69-43fc-8ebd-21819a7463fb)。

另可执行 `python tools/check_public_rtf.py js`。脚本临时下载固定版本的 [Apache POI Outlook 3.0 样本](https://github.com/apache/poi/blob/9af0ab6b9eadf71f7a3f1ea1a8877d286f112e1c/test-data/hsmf/outlook_30_msg.msg)，核对原件摘要，再与独立读取器取得的 25,200 字节 RTF 正文比较。

### 核对多语言与空白正文

运行 `python tools/preview_samples.py samples-generated/preview`，在新目录生成 8 封合成邮件。以 `east-asian-font.msg` 为例，运行 `moon run examples/index --target js -- samples-generated/preview/east-asian-font.msg` 应得到 `ID: 你好 END`。`python tools/verify.py js` 会独立生成并逐封核对信封、索引、导出清单及 RTF 字节，另测同一段落的 13 种字符集和转发中的空白正文。

| 文件名，不含 `.msg` | 索引 `body` 应包含的完整文本 |
| --- | --- |
| `basic` | 两行，依次为 `你好` 和 `学习` |
| `unicode-pair` | `ID 😀` 后接一个制表符和 `X` |
| `east-asian-font`、`cyrillic-font` | 分别为 `ID: 你好 END`、`ID: Привет END` |
| `empty-plain`、`space-plain` | 两行，依次为 `Case 42` 和 `Answer` |
| `alternate` | `Price €` |
| `multilingual-control` | `Привет` |

字体编号 `\fN` 在分组内生效，离开分组恢复父级设置，`\plain` 恢复默认字体。显式 `\cpgN` 优先于字体的 `\fcharsetN`。已映射的字符集编号为 0、128、129、134、136、161、162、163、177、178、186、204、238。未映射时沿用文档代码页。`\upr` 紧邻的两个分支中，第二个为 `\*\ud` 时只取 Unicode 文本，否则保留第一段。详见 [RTF 字体表及 Unicode 规则](https://latex2rtf.sourceforge.net/rtfspec_6.html)。

索引示例在每层邮件优先使用非空白纯文本，保留首尾空格。纯文本缺失、为空或全为空白且存在 RTF 预览时，索引采用该预览。库仍保留原生 `text`、`html` 和独立的 `rtf_text`。只有 HTML 的邮件可读取索引的 `html` 字段。

### 导出一张工单的全部附件

```sh
moon run cmd/moonmsg --target js -- extract samples-generated/invoice.msg samples-generated/export
```

新目录中的 `manifest.json` 记录原文件名、导出名、长度和 SHA-256。两个文件分别保存为 `part-0.bin` 与 `part-1.bin`，摘要分别以 `f5d1644acbdd` 和 `de71a67d3090` 开头。每次导出需要一个新目录，父目录须存在。文件名中的目录分隔符只作为清单里的数据保存。

### 分层保存转发邮件

```sh
python tools/forward.py samples-generated/forward.msg --v4
moon run cmd/moonmsg --target js -- inspect samples-generated/forward.msg
moon run examples/index --target js -- samples-generated/forward.msg
moon run cmd/moonmsg --target js -- extract samples-generated/forward.msg samples-generated/forward-export
```

根邮件 Cover 有四个附件位置。索引和清单中的 `embedded` 数组包含两封都叫 `request.msg` 的邮件。每条记录的 `index` 是它在本层的位置，`message` 是该邮件的独立记录。没有转发时省略 `embedded`。普通附件按 `part-N.bin` 导出，邮件按 `mail-N/` 建目录，每层的 `manifest.json` 均相对当前目录列出内容。原始文件名只写在清单里。

| 邮件目录 | 主题与正文 | 本层文件 |
| --- | --- | --- |
| 根目录 | Cover，纯文本 | part-0.bin 和 part-2.bin |
| mail-1 | 工单，只有 RTF，正文可检索 | part-0.bin、零字节的 part-2.bin 与 body.rtf |
| mail-1/mail-1 | Тест，俄文主题和中文 HTML | 4096 字节的 part-0.bin |
| mail-3 | Reply，纯文本、HTML 和 RTF 并存 | part-0.bin 与 body.rtf |

六个普通文件原名均为 `report.csv`。可核对 `mail-1/part-0.bin` 中完整的 6 个 ASCII 字节 `ticket`，以及 `mail-3/part-0.bin` 中的 `sibling`。再次写入同一目录会失败。遇到内层损坏或不支持的附件方法，整封邮件返回错误，盘点仍继续处理下一项。

### 盘点含损坏文件的邮件档案

```sh
moon run cmd/moonmsg --target js -- inventory README.md samples-generated/invoice.msg
```

这里有意用 README 作无效输入。输出是按参数顺序排列的 JSON 数组，第一项包含路径与错误，第二项包含完整邮件清单。出现失败项时进程以非零状态退出。全部输入有效时退出码为零。

## 在独立项目中使用库

在仓库外新建一个 MoonBit 可执行模块，执行 `moon add moonbitlang/x@0.5.5` 和 `moon add Xpeng/moonmsg@0.2.3`，把下面两段分别放入该模块的 `moon.pkg` 和 `main.mbt`。

```moonbit
import {
  "Xpeng/moonmsg" @mail,
  "moonbitlang/core/env",
  "moonbitlang/x/fs",
}
pkgtype(kind: "executable")
```

```moonbit
fn main raise {
  let args = @env.args()
  let message = @mail.parse(@fs.read_file_to_bytes(args[args.length() - 1]))
  let child = message.embedded[0]
  println(Json([Json(child.index), Json(child.message.envelope),
                Json(child.message.attachments[0].data.length())]).stringify())
}
```

对上文生成的三层样本运行 `moon run . --target js -- /path/to/forward.msg`。结果为序号 1、主题为“工单”的信封和长度 6。此示例假定样本含转发和附件。处理任意输入时应捕获 `MsgError`，先遍历数组再读取内容。库调用本身无需文件系统。`Message.attachments` 只存普通文件，`Message.embedded` 存内嵌邮件，两种记录的 `index` 使用同一层内按存储名排序的零起点位置。已有调用方若手工构造结构体，需补上新增字段。

## 独立核对

```sh
moon fmt --check
moon check --target js --deny-warn
moon build --target js
moon test --target js
moon test --target js --release
python tools/verify.py js
python tools/check_forward.py js
python tools/check_difat.py js
python tools/check_consumer.py js
python tools/check_external.py js
```

在有 C 工具链的环境里可将上述目标替换为 `native`。Windows Native 使用 Visual Studio x64 开发者命令提示符。检查脚本用 msgforge 和 Aspose.Email FOSS 分别生成 MSG，用独立读取器、原始明文字段和 Python 标准库的 SHA-256 核对输出，覆盖两个同名附件、4095/4096 字节分界、空附件、密送、多层嵌套与损坏分支拒绝、二次导出及批量盘点。线上运行记录见 [GitHub Actions](https://github.com/pxgt/moonmsg/actions)。

独立消费者在全新模块中核对 registry 版本、运行 README 示例，并逐项核对四封邮件、六个文件的全部字节和两份 RTF。另对上述 8 封邮件逐一检查公开 API 的预览、原生纯文本属性和原始 RTF 字节。发布前 CI 的 `--local` 只用于测试待发布源码。外部测试脚本会下载固定 [Apache POI 邮件](https://github.com/apache/poi/tree/9af0ab6b9eadf71f7a3f1ea1a8877d286f112e1c/test-data/hsmf)，先核验 SHA-256，再与独立解析的主题、正文及附件字节比较。样本仅在临时目录中处理。Linux 还会在内层写入时触发真实路径长度错误，确认已创建的文件和目录被清理。

## 支持范围与来源

### 0.2.3 兼容范围

本期实现微软 **MS-OXMSG 修订版 18.0（2025-05-20）中普通邮件的只读流程**，底层按照 **MS-CFB 修订版 13.0（2026-10-26）** 读取 v3/v4 容器。交付对象是 `IPM.Note` 邮件及嵌套转发邮件。其他 Outlook 项目类型（联系人、约会、任务）、MSG 写回和界面渲染均在本期范围之外。[MS-OXMSG 修订记录](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/b046868c-9fbf-41ae-9ffb-8de2bd4eec82) · [MS-CFB 修订记录](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/53989ce4-7b05-4f8d-829b-d08d6148375b)

| 月底交付项 | 评审可观察的结果 | 当前进度 |
| --- | --- | --- |
| Unicode 和旧编码邮件 | 解码主题、地址、显示名、纯文本及附件名。String8 覆盖 US-ASCII（20127）、ISO-8859-1（28591）、Windows-1250 至 1258、932、936、949、950、54936 和 65001。收件人和附件继承邮件代码页。显式未知代码页报错。 | 已实现，17 个代码页与 Python 的独立编码结果对照。 |
| 纯文本及 HTML | `text` 和 `html` 分别保留原文。纯 HTML 邮件返回完整标记，双正文同时保留。支持 0x1013 的二进制、Unicode 和 String8 表示。 | 已实现。可运行 `python tools/verify.py js`，或将目标换为 `native`。 |
| RTF 正文 | 按 MS-OXRTFCP 15.0 解开 0x1009 的 LZFu 压缩及 MELA 原样封装，公开 API 返回原始 RTF 字节，CLI 可导出 body.rtf。RTF 单正文可索引，多种正文并存时各自保留。 | 已实现。用独立压缩器构造输入，对照原始字节和含中文的可见正文。 |
| 普通附件和嵌套转发 | 同名文件独立导出，长度和 SHA-256 可复核。转发邮件须能读取内层主题、正文与附件，并按层级区分同名文件。 | 已实现。支持方法 1 的普通文件、方法 5 的[内嵌邮件存储](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/421856d8-f6ab-40a8-b01a-989e5a02e191)，接受[标准 24 字节属性头](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/2fa308e0-8326-46db-af78-5811a355fc73)和另带 8 个保留零字节的写入器变体。 |
| 容器与错误 | v3/v4、常规和小扇区、外部 DIFAT 各有独立样本；盘点遇损坏项记录路径及原因，继续处理下一封。 | 已实现。v4 样本含多个目录扇区。v3 大文件样本使用 259 个 FAT 扇区及两页[外部 DIFAT](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/0afa4e43-b18f-432a-9917-4f276eca7a73)，逐字节核对 16,777,472 字节附件。 |

String8 读取消息代码页（0x3FFD）。缺省或为零时使用调用方的 `fallback_codepage`，默认 1252。二进制 HTML 依次按 BOM、Internet 代码页（0x3FDE）、消息代码页处理，以原文字符串交给调用方。支持列表内的多字节编码依照 WHATWG 解码表处理。输入限额为 128 MiB 和 65,536 个目录项。整棵树最多 32 层内嵌邮件，解压后 RTF 总量不超过 128 MiB。引用式附件、OLE 对象、创建新 MSG、还原 RTF 排版和渲染 HTML 均不支持。导出使用空闲的新目录名，请选择自己可控的父目录。[消息代码页](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxprops/9199035b-d1c6-4404-9418-c971ead604c2) · [HTML 正文字段](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxprops/dce33134-255b-40f2-8b14-dba534fc298c)

字符集转换依赖 [LL728/moon_encoding 0.2.0](https://mooncakes.io/docs/LL728/moon_encoding@0.2.0)（Apache-2.0）。独立测试使用 Python 标准编码器构造预期字节，由 Aspose.Email FOSS 写入合成 MSG；公开仓库中只包含样本配方。

解析代码按微软公开的 [MS-OXMSG](https://learn.microsoft.com/en-us/openspecs/exchange_server_protocols/ms-oxmsg/) 和 [MS-CFB](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-cfb/) 编写。输入邮件、地址和附件内容由本仓库脚本合成。测试时从 PyPI 安装 [msgforge](https://pypi.org/project/msgforge/1.0.0/) 和 [Aspose.Email FOSS](https://pypi.org/project/aspose-email-foss/26.3/)。仓库提供生成配方与测试，不分发第三方邮件或工具二进制。文件 I/O 与摘要使用包管理器依赖 `moonbitlang/x`。许可证见 [LICENSE](LICENSE)。

本项目采用 MIT 许可证，开发和测试使用了 AI 辅助。协议字典的来源、范围和许可详见 [NOTICE.md](NOTICE.md)。
