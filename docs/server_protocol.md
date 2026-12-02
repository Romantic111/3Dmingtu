# 联机对战 WebSocket 协议说明（v1.0）

客户端通过 [online_client.gd](../scripts/net/online_client.gd) 使用 WebSocket 文本帧（UTF-8 JSON）与权威服务器通信。
默认连接地址为 `ws://127.0.0.1:8765/ws`，可在「匹配对战」或「开房间」界面直接修改并自动持久化至 `user://network_config.json`。

## 消息信封格式

所有双向消息均采用统一 JSON 对象：

```json
{
  "type": "<message_type>",
  "payload": {}
}
```

---

## 1. 客户端 → 服务器（Client → Server）

### 心跳
* `ping`：`{"ts": 1700000000000}`（客户端每 15 秒发送一次）

### 账号鉴权（可选接入）
* `auth_register`：首次注册账号
  * 校验规则：`username` 仅支持英文字母和数字（`^[A-Za-z0-9]+$`）且全服唯一；`nickname` 全服唯一（不同玩家不可重名）；同一玩家的 `username` 与 `nickname` 允许相同。
  ```json
  {
    "username": "player01",
    "password": "secret",
    "nickname": "异学旅人"
  }
  ```
* `auth_login`：已有账号登录（仅需账号与密码）
  ```json
  {
    "username": "player01",
    "password": "secret"
  }
  ```
* 服务端响应 `auth_ok`：`{"username": "player01", "nickname": "异学旅人", "token": "..."}` 或 `error`。

### 匹配对战
* `matchmaking_join`：加入随机匹配队列
  ```json
  {
    "protocol": "1.0",
    "player_name": "旅人",
    "hero_id": "hero_huangquan",
    "deck_id": "deck_huangquan",
    "deck_cards": ["min_...", "spl_..."]
  }
  ```
* `matchmaking_cancel`：退出匹配队列（`{}`）

### 开房间模式
* `room_create`：创建自定义房间
  ```json
  {
    "protocol": "1.0",
    "player_name": "旅人",
    "hero_id": "hero_huangquan",
    "deck_id": "deck_huangquan",
    "deck_cards": ["min_...", "spl_..."]
  }
  ```
* `room_join`：通过房间号加入已有房间
  ```json
  {
    "protocol": "1.0",
    "player_name": "旅人",
    "room_code": "AB12CD",
    "hero_id": "hero_xiaoyan",
    "deck_id": "deck_xiaoyan",
    "deck_cards": ["min_...", "spl_..."]
  }
  ```
* `room_ready`：切换准备状态
  ```json
  {
    "room_code": "AB12CD",
    "ready": true,
    "hero_id": "hero_huangquan",
    "deck_id": "deck_huangquan",
    "deck_cards": ["min_...", "spl_..."]
  }
  ```
* `room_leave`：离开房间（`{"room_code": "AB12CD"}`）

### 对局指令
* `match_command`：提交对局操作。`command` 字段与本地 `YXMatchController.issue_command(command)` 完全同构（如 `mulligan`、`play_card`、`attack`、`hero_power`、`discover_pick`、`choice_pick`、`end_turn`、`surrender`）。
  ```json
  {
    "match_id": "m_1001",
    "command": {
      "type": "play_card",
      "player": 0,
      "instance_id": 12,
      "slot": 4
    }
  }
  ```

---

## 2. 服务器 → 客户端（Server → Client）

* `pong`：`{"ts": 1700000000000}`
* `matchmaking_queued`：`{"queue_size": 2}`
* `matchmaking_cancelled`：`{}`
* `room_created` / `room_updated`：
  ```json
  {
    "room_code": "AB12CD",
    "host_seat": 0,
    "status": "waiting",
    "players": [
      {"player_name": "旅人", "hero_id": "hero_huangquan", "hero_name": "黄泉", "ready": true}
    ]
  }
  ```
* `room_closed`：`{"reason": "房主已解散房间"}`
* `match_started`：匹配成功或房间双方均准备后下发。`view` 为按 `local_seat` 脱敏后的 `YXMatchController.get_view(local_seat)` 快照。
  ```json
  {
    "match_id": "m_1001",
    "local_seat": 0,
    "view": { "...": "YXMatchController.get_view(0) 格式" }
  }
  ```
* `state_changed`：每次指令结算完成后向双方分别推送各自视角的脱敏快照与增量日志。
  ```json
  {
    "match_id": "m_1001",
    "command": "play_card",
    "actor": 0,
    "logs": [],
    "view": { "...": "YXMatchController.get_view(local_seat) 格式" }
  }
  ```
* `command_rejected`：`{"reason": "杀币不足"}`
* `error`：`{"message": "房间不存在或已满"}`

---

## 3. 服务端快速复用建议

项目规则引擎（`scripts/data/`、`scripts/engine/`、`scripts/resolution/`、`scripts/rules/`）全部为纯 `RefCounted` 逻辑类，不依赖任何 UI 节点：
* 可直接在 **Godot 无头服务端**（`godot --headless`）中实例化 `YXMatchController` 托管每场对局；
* 收到 `match_command` 时，服务端用连接绑定的 `seat` 覆盖 `command["player"]` 防伪造，调用 `controller.issue_command(command)`，再将 `controller.get_view(0)` 与 `controller.get_view(1)` 分别推给两名玩家即可。
