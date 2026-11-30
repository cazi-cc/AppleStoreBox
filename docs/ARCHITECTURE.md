<a id="zh-cn"></a>

# AppleStoreBox 系统架构设计

[简体中文](#zh-cn) | [English](#english)

## 系统整体架构

```mermaid
flowchart TD
    subgraph Host["主力用户桌面（Host Session）"]
        CLI["applestorebox CLI"]
        UI["AppleStoreBox.app（原生菜单栏菜单 / 单列卡片主窗口 / 4 页设置窗）"]
        SYNC["HostPreferenceSync（白名单键鼠与外观导出）"]
        RELAY["ProfileLoopbackRelay（127.0.0.1:1590x -> 127.0.0.1:5900）"]
        SS["原生 Screen Sharing.app（高性能 Retina / 最高画质虚拟窗口）"]
    end

    subgraph Security["系统安全防线（root:wheel 0755）"]
        PF["pf 防火墙锚点：dev.applestorebox.loopback（阻断非 lo0 网卡 5900–5902）"]
        DAEMON["LaunchDaemon：dev.applestorebox.pf（重启自动持久生效）"]
        ADMIN["/Library/Application Support/AppleStoreBox（只读特权脚本目录）"]
    end

    subgraph IPC["纯数据共享 IPC（/Users/Shared/AppleStoreBox，权限 1775）"]
        PREFS["host-prefs/snapshot.plist 与 stamp"]
        INTENT["intent_用户名 与 logout_用户名"]
    end

    subgraph Sandbox["隐藏沙盒副号（applestorebox_*，IsHidden=1）"]
        AGENT["LaunchAgent：dev.applestorebox.agent"]
        APPSTORE["原生 App Store.app（独立 accountsd 与钥匙串，免 2FA）"]
    end

    CLI -- "applestorebox:// 协议或独立中继" --> UI
    UI --> SYNC
    SYNC --> PREFS
    UI --> INTENT
    UI --> RELAY
    SS -- "vnc://user@127.0.0.1:1590x" --> RELAY
    RELAY -- "仅走 lo0 回环 127.0.0.1:5900" --> PF
    DAEMON --> PF
    PF --> Sandbox
    AGENT -- "读取并校验白名单偏好" --> PREFS
    AGENT -- "监听跳转与注销信号" --> INTENT
    AGENT --> APPSTORE
    ADMIN -. "执行特权目录内只读代理脚本" .-> AGENT
```

## 虚拟会话与内存回收生命周期

```mermaid
sequenceDiagram
    participant User as 用户
    participant App as AppleStoreBox.app / CLI
    participant IPC as /Users/Shared/AppleStoreBox
    participant Relay as 回环中继 127.0.0.1:1590x
    participant SS as 原生屏幕共享
    participant Agent as 副号 session-agent.sh
    participant AS as 副号 App Store.app

    User->>App: 点击美区副号的「订阅」按钮
    App->>IPC: 导出白名单键鼠/外观快照，并写入 intent=subscriptions
    App->>Relay: 绑定 127.0.0.1:15901 转发至 127.0.0.1:5900
    App->>SS: 拉起 vnc://applestorebox_us@127.0.0.1:15901?quality=full&numVirtualDisplays=0
    SS->>Relay: 建立本机回环 VNC 连接
    Relay->>Agent: macOS 为 applestorebox_us 拉起独立虚拟桌面会话
    Agent->>Agent: 应用白名单键鼠偏好并运行 activateSettings -u
    Agent->>AS: 打开 macappstores://apps.apple.com/account/subscriptions
    Note over User,AS: 用户管理订阅或更新应用（0 Apple ID 密码、0 二次验证）
    User->>SS: 用完直接关闭虚拟窗口
    SS--xRelay: 回环连接断开（2.5 秒防抖等待）
    Relay->>IPC: 写入 logout_applestorebox_us 标志
    Agent->>AS: 优雅退出 App Store
    Agent->>Agent: 触发 loginwindow 注销并执行 launchctl bootout
    Note over Agent,AS: 副号图形会话清空释放内存（Apple ID 登录态永久保留）
```

---

<a id="english"></a>

# AppleStoreBox Architecture

[简体中文](#zh-cn) | [English](#english)

## System Overview

```mermaid
flowchart TD
    subgraph Host["Host User Session (Main Desktop)"]
        CLI["applestorebox CLI"]
        UI["AppleStoreBox.app (Native Menu Bar / Card Window / Tabbed Settings)"]
        SYNC["HostPreferenceSync (Whitelisted HID/UI Export)"]
        RELAY["ProfileLoopbackRelay (127.0.0.1:1590x -> 127.0.0.1:5900)"]
        SS["Native Screen Sharing.app (High Performance Retina / Full Quality)"]
    end

    subgraph Security["System Security Boundary (root:wheel 0755)"]
        PF["pf Anchor: dev.applestorebox.loopback (Blocks !lo0 ports 5900–5902)"]
        DAEMON["LaunchDaemon: dev.applestorebox.pf (Persistent Across Reboots)"]
        ADMIN["/Library/Application Support/AppleStoreBox (Root-Owned Scripts)"]
    end

    subgraph IPC["Data-Only IPC (/Users/Shared/AppleStoreBox, mode 1775)"]
        PREFS["host-prefs/snapshot.plist & stamp"]
        INTENT["intent_user & logout_user"]
    end

    subgraph Sandbox["Hidden Sandbox User (applestorebox_*, IsHidden=1)"]
        AGENT["LaunchAgent: dev.applestorebox.agent"]
        APPSTORE["Native App Store.app (Isolated accountsd & Keychain, Zero 2FA)"]
    end

    CLI -- "applestorebox:// URL or standalone relay" --> UI
    UI --> SYNC
    SYNC --> PREFS
    UI --> INTENT
    UI --> RELAY
    SS -- "vnc://user@127.0.0.1:1590x" --> RELAY
    RELAY -- "lo0 only: 127.0.0.1:5900" --> PF
    DAEMON --> PF
    PF --> Sandbox
    AGENT -- "Reads whitelisted prefs" --> PREFS
    AGENT -- "Reads intent / logout" --> INTENT
    AGENT --> APPSTORE
    ADMIN -. "Executes root-owned script" .-> AGENT
```

## Virtual Session & Memory Lifecycle

```mermaid
sequenceDiagram
    participant User
    participant App as AppleStoreBox.app / CLI
    participant IPC as /Users/Shared/AppleStoreBox
    participant Relay as Loopback Relay 127.0.0.1:1590x
    participant SS as Screen Sharing.app
    participant Agent as Sandbox session-agent.sh
    participant AS as Sandbox App Store.app

    User->>App: Click "Subscriptions" on US account
    App->>IPC: Export whitelisted host HID/UI prefs & write intent=subscriptions
    App->>Relay: Bind 127.0.0.1:15901 -> 127.0.0.1:5900
    App->>SS: Open vnc://applestorebox_us@127.0.0.1:15901?quality=full&numVirtualDisplays=0
    SS->>Relay: Connect over loopback
    Relay->>Agent: macOS spawns virtual Aqua session for applestorebox_us
    Agent->>Agent: Apply whitelisted prefs & run activateSettings -u
    Agent->>AS: Open macappstores://apps.apple.com/account/subscriptions
    Note over User,AS: User manages subscriptions (0 Apple ID password, 0 2FA)
    User->>SS: Close virtual window
    SS--xRelay: Loopback TCP closes (2.5s debounce)
    Relay->>IPC: Write logout_applestorebox_us
    Agent->>AS: Quit App Store gracefully
    Agent->>Agent: Trigger loginwindow logout & launchctl bootout
    Note over Agent,AS: Sandbox GUI session exits (~0 GUI RAM idle, Apple ID stays signed in)
```
