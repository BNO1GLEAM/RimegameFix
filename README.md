# Riem游戏内不显示候选词修复

> 本项目 目的在于修复游戏内窗口候选词不能显示只能盲打的问题，代码由AI辅助生成// 本项目在版本	Windows 10 专业版，版本号	2009，OS 内部版本	19045.6456内，使用Rime最新构建版本0.18.0(2026-12-18)实验通过


## 功能特性

- 这个文件夹里有什么

- 1. weaselx64-original.dll
   小狼毫 0.18.0 官方原始 64 位 TSF DLL（从本机官方安装备份）。
   SHA-256：E7469CF6B2E1E47755F41EDF8C0C3C5A3E9F68FF4D7D019BD24024E3BA8A67BE
   大小：1,076,736 字节

- 2. weaselx64-fixed-v3.dll
   第三版修复 DLL：解决游戏内候选框不显示（自适应回退显示），并修复第二版闪退
   （全量重编消除了类布局不一致，另含引用计数/回调异常保护）。
   SHA-256：A255D8966485892FD26917D37D76694783CDC524AD1A4240221B44B68BDBF86A
   大小：1,115,136 字节

- 3. 一键替换修复版.bat
   一键替换为第三版修复 DLL，替换完成后自动执行小狼毫重新部署。

- 4. 一键恢复原始版.bat
   一键恢复为官方 0.18.0 原始 DLL，同样会自动执行小狼毫重新部署。

- 5. replace-weasel.ps1
   上面两个 BAT 调用的实际脚本，包含哈希校验、备份、原子替换、重新部署和日志。
   不需要手动双击它，直接使用 BAT 即可。

- 6. README.txt
   说明文件

## 如何使用
点击右上角绿色Code下载本项目压缩包，按需执行脚本
如果不生效，请检查rime的weasel.yaml或者是weasel.custom.yaml配置，将所需游戏添加inline_preedit配置
custom.yaml需要使用patch模式代码如下!patch模式必须保证缩进正确，具体请查询rimewiki或者是问问豆包，patch模式好处在于rime方案更新不会被覆盖。：
>  patch: 
  app_options:
    "League of Legends.exe":
      inline_preedit: false
    "DeltaForceClient-Win64-Shipping.exe":
      inline_preedit: true

如果不用patch模式就在weasel.yaml里面找到app_options，添加程序代码同下：
>  app_options:
    "League of Legends.exe":
      inline_preedit: false
    "DeltaForceClient-Win64-Shipping.exe":
      inline_preedit: true
 
## 🔴重要提醒
🔴使用前请备份自己的Rime配置！rime版本必须为Rime版本为0.18.0(2026-12-18)，其他版本请自测，不保证能运行
- 替换 DLL 后必须重启电脑（或至少完全退出所有加载过小狼毫的进程和游戏平台，因为涉及到替换system32下面的小狼毫dll）。
  已经在运行的程序不会自动加载新 DLL，仍会使用内存里的旧版本。
- 如果游戏没有候选框但也不闪退，请确认重启后再试；若还有问题，把
  deploy-log-时间.txt 和 Windows 事件查看器里的新报错一起提供。（如果有时间我会用AI修复）
- 如果脚本提示“目标是不认识的小狼毫 DLL 版本”，说明当前 DLL 不是本包支持的
  0.18.0 原始版或历史补丁版，脚本会拒绝覆盖以免误伤；请先确认版本。
- 若替换时提示文件被占用，重启电脑后重新双击 BAT 即可（重启后没有旧进程占用）。
- 日志文件保存在本文件夹，若多次运行会生成多份 deploy-log-时间.txt。

