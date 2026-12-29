# fix(WeaselTSF): publish candidates reliably in games that suppress the candidate UI

> 建议分支名：`fix/tsf-candidates-in-games`
> 建议提交信息（首行 72 字符内）：
> `fix(WeaselTSF): publish candidates when host suppresses the candidate UI`

## 问题（Problems）

自 0.18.0 起，在部分游戏里打字时**完全看不到候选框，只能盲打**：

| 游戏 | 表现 |
| --- | --- |
| 三角洲行动 (Delta Force) | 宿主自己绘制候选列表，但 0.18.0 不发布候选，游戏侧也拿不到数据；第一版修复后出现“游戏内候选框 + 小狼毫候选窗”两个窗口 |
| 英雄联盟 (LoL)、DOTA2 等 | 宿主在 `BeginUIElement` 返回 `pbShow = FALSE` 却**从不绘制**，小狼毫也遵守了 `pbShow`，于是两头都没有候选框 |

关联 issue：rime/weasel#1964、rime/weasel#2004。0.17.4 正常，换成 0.18.0 才出现。

## 根因（Root cause）

0.18.0 为消除候选窗位置闪烁，把“候选数据更新”和“候选窗显示”改成延迟发布，引入两处依赖：

1. **完全信任宿主的 `pbShow`**
   `WeaselTSF/CandidateList.cpp` 中 `StartUI()` 只在 `_pbShow` 为真时创建窗口，`UpdateUI()` 用 `Show(_pbShow)`。
   部分游戏在 `ITfUIElementMgr::BeginUIElement` 里返回 `pbShow = FALSE`（声明“我自己画候选”），实际既不画也不读候选 → 无候选框。

2. **候选更新挂起直到文本范围会话成功**
   `WeaselTSF/WeaselTSF.cpp` 把候选更新暂存到 `_pendingUIContext`，只有 `CGetTextExtentEditSession::DoEditSession()` 走通 `_SetCompositionPosition()` 后，才由 `_FlushPendingUI()` 发布。
   游戏里 `GetActiveView` / `GetSelection` / `RequestEditSession` / `GetTextExt` 常失败或返回空矩形，这些分支直接 `return E_FAIL`，挂起的候选更新**永远不会发布**。

配置项（`inline_preedit`、`page_size` 等）只影响样式与内联预编辑能力，无法改变上述两条 TSF 逻辑。

## 改动（Changes）

补丁：`0001-fix-tsf-publish-candidates-in-games.patch`（基于 upstream `0.18.0`，`git am` / `git apply` 均可直接应用）
统计：3 files changed, 192 insertions(+), 11 deletions(-)

### 1. `WeaselTSF/CandidateList.cpp` / `CandidateList.h`：自适应回退候选窗

- `UpdateUI()` 分支重写：
  - 非组合状态：取消定时器、`Show(FALSE)`；
  - `_pbShow == TRUE`：保持 0.18.0 原样直接显示；
  - `_pbShow == FALSE` 且宿主已读候选（`_hostReadCandidates`）：隐藏小狼毫回退窗，只让宿主绘制；
  - 候选为空：取消定时器并隐藏；
  - `_pbShow == FALSE` 且宿主未读候选：启动 200 ms 回退定时器（`kCandidateFallbackDelayMs`）。
- `GetString()`：宿主读取候选项时调用新方法 `_OnHostReadCandidates()`，**只置标志，不在回调里操作窗口**（避免在宿主枚举回调中重入）。
- `_FallbackTimerProc()` / `_ArmFallbackTimer()` / `_CancelFallbackTimer()` / `_OnFallbackTimer()`：线程定时器（`SetTimer(nullptr, 0, …)`）+ `std::mutex` 保护的 `std::map<UINT_PTR, CCandidateList*>` 映射；持有 COM 引用，回调中捕获全部异常，防止异常越过窗口消息边界终止宿主进程。
- `StartUI()` / `EndUI()` / `Destroy()` / `DestroyAll()`：统一取消定时器并复位 `_hostReadCandidates`、`_fallbackShown`。
- 回退窗创建时先在隐藏态 `Refresh()` 预热 Direct2D 资源，避免第一帧空白。
- `AddRef/Release` 改用 `InterlockedIncrement/Decrement`（原版为普通 `++`/`--`，定时器多线程访问时需要原子操作）。

### 2. `WeaselTSF/Composition.cpp`：不再让候选更新搁浅

在 `CGetTextExtentEditSession::DoEditSession()` 的失败分支调用 `_pTextService->_FlushPendingUI()`：

- `ITfInsertAtSelection` 取不到；
- `GetSelection` 失败；
- `GetTextExt` 失败或返回空矩形（`rc.left == 0 && rc.top == 0`）。

同时 `WeaselTSF::_UpdateCompositionWindow()` 在 `GetActiveView` 失败、会话创建失败或 `RequestEditSession` 失败时也会 flush。
`_FlushPendingUI()` 先清 `_hasPendingUI` 再 `_UpdateUI()`，而 `_UpdateUI()` 只更新候选数据、不发起文本范围会话，因此不会递归。

### 行为矩阵

| 宿主 | 原有行为 | 打补丁后 |
| --- | --- | --- |
| 普通桌面程序（`pbShow = TRUE`） | 小狼毫窗口 | 不变 |
| 三角洲行动（`pbShow = FALSE` 且读 `GetString`） | 无候选框 | 宿主绘制，小狼毫回退窗自动取消 |
| LoL / DOTA2（`pbShow = FALSE` 且不读候选） | 无候选框（盲打） | 约 200 ms 后显示小狼毫候选窗 |

## 构建与验证（Build & Verification）

- `git apply --check` / `git apply` 在 upstream 0.18.0 干净副本上通过，应用结果与本地构建源文件逐字节一致（忽略 CRLF）。
- 本机用 MSVC 14.44.35207 + Windows SDK 10.0.19041.0 + xmake 编译 x64 release `WeaselTSF`，产出 `weaselx64.dll` 1,115,136 字节，SHA-256 `A255D8966485892FD26917D37D76694783CDC524AD1A4240221B44B68BDBF86A`。
- `dumpbin /exports` 68 个导出（含 `DllGetClassObject`、`DllRegisterServer`、`DllCanUnloadNow`）；`dumpbin /dependents` 仅系统库，无新增运行时依赖（`/MT` 静态链接）。
- 64 位 Python `LoadLibrary` 测试：加载成功，`DllCanUnloadNow` 返回 `S_OK`，CLSID `{A3F4CDED-B1E9-41EE-9CA6-7B4D0DE6CB0A}` 的 `IClassFactory` 成功获取并释放。
- 部署到本机：`C:\Windows\System32\weasel.dll` 与 `<WeaselRoot>\weaselx64.dll` 均已替换为上述哈希，`WeaselDeployer.exe /deploy` 退出码 0，Rime 日志 `finished updating schemas: 4 success, 0 failure`。
- 真实游戏内验收**尚未完成**（本机无法在构建环境内启动游戏），需维护者/用户重启后在三角洲行动与英雄联盟实测。

> 构建说明：本机便携链接器对原项目 `/GL` + `/LTCG` 支持不完整，构建时临时去掉根 `xmake.lua` 中的 `/GL`、`/LTCG`，构建后已还原；最终只改 `CandidateList.cpp`、`CandidateList.h`、`Composition.cpp` 三个文件。

## 复现与验证步骤（Reviewer）

1. `git am 0001-fix-tsf-publish-candidates-in-games.patch`
2. 构建 x64。**注意必须全量重建 WeaselTSF 全部 `.cpp`**：`CandidateList.h` 新增了成员，只重编 `CandidateList.cpp` 会导致其余 `.obj` 沿用旧类布局、`sizeof(CCandidateList)` 不一致，堆损坏闪退（本机第二版即折损于此）。
3. 重启后在普通记事本、三角洲行动、英雄联盟分别测试中文输入；壁纸/LOL 场景确认约 200 ms 后出现候选窗，三角洲只保留游戏内候选列表。

## 待讨论点（Open questions）

- `kCandidateFallbackDelayMs = 200` 为经验值，可按兼容性反馈调整；
- 是否把回退逻辑做成 `weasel.yaml` 可关开关（例如 `caret_capture` 同类风格）；
- `AddRef/Release` 原子化是否应作为独立 PR 提交（本补丁将其并入，因定时器回调在线程消息循环中访问对象）。
