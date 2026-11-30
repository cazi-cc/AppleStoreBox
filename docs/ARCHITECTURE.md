# AppleStoreBox Architecture

## System Overview

```mermaid
flowchart LR
    subgraph Host["Host User Session (Main Desktop)"]
        UI["AppleStoreBox.app<br/>(Menu Bar / Main Window)"]
        CLI["applestorebox CLI"]
        SYNC["HostPreferenceSync<br/>(Whitelisted HID/UI Export)"]
        RELAY["ProfileLoopbackRelay<br/>127.0.0.1:1590x -> 127.0.0.1:5900"]
        SS["Native Screen Sharing.app<br/>(Retina Virtual Window)"]
    end

    subgraph Security["System Security Boundary (root:wheel 0755)"]
        PF["pf Anchor: dev.applestorebox.loopback<br/>Block !lo0 -> port 5900 (IPv4/IPv6)"]
        DAEMON["LaunchDaemon: dev.applestorebox.pf<br/>(Persistent Across Reboots)"]
        ADMIN["/Library/Application Support/AppleStoreBox/<br/>applestorebox-admin.sh · session-agent.sh · apply-host-prefs.py"]
    end

    subgraph IPC["Data-Only IPC (/Users/Shared/AppleStoreBox, 1775)"]
        PREFS["host-prefs/snapshot.plist + stamp"]
        INTENT["intent_<user> / logout_<user>"]
    end

    subgraph Sandbox["Hidden Sandbox User (applestorebox_*, IsHidden=1)"]
        AGENT["LaunchAgent: dev.applestorebox.agent"]
        APPSTORE["Native App Store.app<br/>(Isolated accountsd + Keychain, Zero 2FA)"]
    end

    CLI -- "applestorebox:// URL or standalone relay" --> UI
    UI --> SYNC
    SYNC --> PREFS
    UI --> INTENT
    UI --> RELAY
    SS -- "vnc://user@127.0.0.1:1590x" --> RELAY
    RELAY -- "127.0.0.1:5900 (lo0 only)" --> PF
    PF --> Sandbox
    DAEMON --> PF
    AGENT -- "Reads whitelisted prefs" --> PREFS
    AGENT -- "Reads intent / logout" --> INTENT
    AGENT --> APPSTORE
    ADMIN -. "Executes (read-only root owned)" .-> AGENT
```

## Virtual Session & Memory Lifecycle

```mermaid
sequenceDiagram
    participant User
    participant AppleStoreBox as AppleStoreBox.app / CLI
    participant IPC as /Users/Shared/AppleStoreBox
    participant Relay as Loopback Relay (127.0.0.1:1590x)
    participant SS as Screen Sharing.app
    participant Agent as Sandbox session-agent.sh
    participant AS as Sandbox App Store.app

    User->>AppleStoreBox: Click "Subscriptions" on US account
    AppleStoreBox->>IPC: Export whitelisted host HID/UI prefs + write intent="subscriptions"
    AppleStoreBox->>Relay: Bind 127.0.0.1:15901 -> 127.0.0.1:5900
    AppleStoreBox->>SS: Open vnc://applestorebox_us@127.0.0.1:15901
    SS->>Relay: Connect over loopback
    Relay->>Agent: macOS spawns virtual Aqua session for applestorebox_us
    Agent->>Agent: Apply whitelisted prefs + activateSettings -u
    Agent->>AS: Open macappstores://apps.apple.com/account/subscriptions
    Note over User,AS: User manages subscriptions (0 Apple ID password, 0 2FA)
    User->>SS: Close virtual window
    SS--xRelay: TCP connections close (2.5s debounce)
    Relay->>IPC: Write logout_applestorebox_us
    Agent->>AS: Quit App Store gracefully
    Agent->>Agent: loginwindow logout + launchctl bootout gui/<uid>
    Note over Agent,AS: Sandbox GUI session exits (~0 GUI RAM idle; Apple ID stays signed in)
```
