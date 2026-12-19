# 个人聚合阅读中心：FreshRSS + RSSHub + NetNewsWire

目标：不付订阅费、没有强制 AI 弹窗，把**独立博客 / 网站、Telegram 公开频道、Twitter (X) 博主**聚合到一处，并通过 Tailscale 在 Mac / iPhone / iPad 之间同步已读状态。

本仓库就是这个方案的部署单元。本文说明它的结构、部署方式和使用者需要手动完成的步骤。

---

## 一、架构

```mermaid
flowchart LR
    blog["博客 / 网站原生 RSS"] --> freshrss["FreshRSS (127.0.0.1:28130)"]
    tg["Telegram 公开频道"] --> rsshub["RSSHub + Redis (容器内网 rsshub:1200，宿主机 127.0.0.1:28131)"]
    tw["Twitter / X (专用小号 token)"] --> rsshub
    rsshub --> freshrss
    freshrss --> ts["tailnet-serve → Tailscale HTTPS (同端口 28130)"]
    ts --> web["网页 / 手机 PWA (刷 TG、推特多图)"]
    ts --> nnw["NetNewsWire (读长文)"]
```

- **FreshRSS**：只监听 `127.0.0.1:28130`，不暴露公网。
- **RSSHub / Redis**：RSSHub 除容器地址 `rsshub:1200` 外，还监听宿主机 `127.0.0.1:28131`；Redis 没有宿主机端口。FreshRSS 通过容器内网 `http://rsshub:1200/<路由>` 访问 RSSHub，订阅源 URL 保持不变。
- **宿主机调用**：同机进程用 `http://127.0.0.1:28131/<路由>` 按需调用；不经 Tailscale 暴露。每次调用 Twitter 路由都会消耗同一个小号的 token，所以调用方按需抓取，不要轮询。
- **对 tailnet 设备开放**：交给本机的 `tailnet-serve` 工具按注册表在同一端口提供 HTTPS，**不手动执行 `tailscale serve`**。
- 宿主机放在家庭宽带下，可以直连 Twitter / Telegram。家宽 IP 比机房 IP 更不容易触发推特风控。

## 二、部署方式（与仓库一致，以仓库为准）

| 项目 | 做法 |
| :--- | :--- |
| 编排 | `compose.yaml`，变量来自 `CREW_SERVICE_DIR`、`CREW_IMAGE`、`CREW_SECRETS`。不设 `container_name` |
| 镜像 | FreshRSS 在 `Dockerfile`，RSSHub / Redis 在 `compose.yaml`，都**按 tag + digest 固定**。升级时在一个 PR 里只改 digest，并写明原因 |
| 数据 | `${CREW_SERVICE_DIR}/data/freshrss`、`${CREW_SERVICE_DIR}/data/extensions`，不放在仓库里 |
| 凭据 | 可选文件 `${CREW_SECRETS}/freshrss-rsshub.env`，只传给 RSSHub（例如 `TWITTER_AUTH_TOKEN`），不提交到仓库，也不放在 compose 旁边的 `.env` |
| 资源 | 每个服务都有内存、CPU、pids 上限，日志轮转 20m × 5 |
| 启动 | **不手动 `docker compose up`**。合并到 main 的提交由部署工具在本机发布 |
| 内网白名单 | FreshRSS 默认禁止抓取内网地址（防 SSRF）；compose 里设 INTERNAL_HOST_ALLOWLIST=rsshub:1200，只放行 RSSHub 容器，不要填 *。UI 对应：设置 → 管理 → 系统配置 → Internal Host Allowed list |
| 校验 | `CREW_IMAGE=x CREW_SERVICE_DIR=/tmp/x CREW_SECRETS=/tmp/s docker compose config -q` |

## 三、刷新频率与分类

FreshRSS 的定时刷新是 `CRON_MIN=13,43`，即**每 30 分钟一次**。单个订阅源的刷新间隔不能低于这个周期，只能设得更长。RSSHub 自身另有 10 分钟缓存（`CACHE_EXPIRE=600`）。

刷新间隔只能按单个订阅源设置（订阅源设置 → 高级 → “不要自动刷新得比这更频繁”），分类上没有这个选项；全局默认值在 设置 → 归档。

| 分类 | 收录内容 | 刷新间隔（在 FreshRSS 订阅源设置里调） | 说明 |
| :--- | :--- | :--- | :--- |
| 深度长文 (Blogs) | 独立博客、周刊 | 全局默认（设置 → 归档，建议 30 分钟） | 只输出摘要的站点，可在订阅源设置里配置 CSS 选择器抓全文 |
| 电报频道 (Telegram) | 公开频道 | 全局默认（设置 → 归档，建议 30 分钟） | 保留正文、多图和原消息链接 |
| 推特动态 (Twitter) | 关注的博主 | **2 小时或更长** | 见下方“Twitter 谨慎使用” |

### Twitter 谨慎使用

- 只用**专门注册的小号**取 `auth_token`，绝不用主力账号。token 写进 `${CREW_SECRETS}/freshrss-rsshub.env` 的 `TWITTER_AUTH_TOKEN`。
- 刷新间隔调到 **2 小时或更长**，订阅的博主控制在少量（建议先 10～20 个），确认稳定后再慢慢加。
- 不要在短时间内批量导入大量推特源。分批添加，避免一次性对同一账号发出大量请求。
- 小号被限流或 token 失效时，推特源会报错。此时到 FreshRSS 里暂停推特分类，换 token 后再恢复，不要反复重试。
- 获取 token：用无痕窗口登录小号 → 开发者工具 → Application → Cookies → `https://x.com` → 复制 `auth_token` 的值。

## 四、订阅地址格式

| 信息源 | 填入 FreshRSS 的地址 | 前提 |
| :--- | :--- | :--- |
| 普通博客 / 网站 | 原生 RSS / Atom / JSON 地址 | 无 |
| 无原生 RSS 的网站 | `http://rsshub:1200/<路由>` | 走容器内网 |
| Telegram 公开频道 | `http://rsshub:1200/telegram/channel/<频道ID>` | 无需登录或 Bot Token |
| Twitter / X 博主 | `http://rsshub:1200/twitter/user/<用户名>` | 需配置 `TWITTER_AUTH_TOKEN` |

## 五、阅读方式

- **刷 TG / 推特多图**：用 FreshRSS 网页的阅读视图，可以滚动自动标为已读。在手机上用 Safari 打开 tailnet 地址，然后选“添加到主屏幕”当 PWA 使用。
- **读长文**：用 NetNewsWire（Mac / iPhone / iPad，免费开源），通过 FreshRSS 的 Google Reader API 同步已读状态。

## 六、首次启动后需手动完成的步骤

1. **放行 RSSHub**：若添加 rsshub:1200 的源报“添加失败”且日志有 URL is not allowed to be resolved，确认系统配置里的 Internal Host Allowed list 含 rsshub:1200（compose 已通过 INTERNAL_HOST_ALLOWLIST 设置）。
2. **开启 API**：设置 → 认证 → 勾选“允许 API 访问”。设置 → 账户 → API 管理 → 单独设置一个 **API 密码**（客户端用这个密码，不用网页登录密码）。
3. **检查 HTTPS 地址**：FreshRSS 位于 Tailscale HTTPS 之后。确认页面链接和 API 地址显示为 `https://…:28130/api/greader.php`。如果显示成 http 或本机地址，就在 FreshRSS 设置里把 base URL 改成 tailnet 的 HTTPS 地址。
4. **绑定 NetNewsWire**：Accounts → `+` → FreshRSS。用户名填 FreshRSS 用户名，密码填 API 密码，API URL 填 `https://<tailnet 主机名>:28130/api/greader.php`。
5. **从 Folo 迁移**：Folo 导出的 OPML 里，RSSHub 源通常写成 `rsshub://` 或公共实例 `https://rsshub.app/`，先替换成本地地址再导入（订阅管理 → 导入 / 导出）：

   ```python
   from pathlib import Path

   src = Path("folo.opml").read_text(encoding="utf-8")
   converted = (
       src.replace("rsshub://", "http://rsshub:1200/")
       .replace("https://rsshub.app/", "http://rsshub:1200/")
   )
   Path("freshrss_ready.opml").write_text(converted, encoding="utf-8")
   ```

   导入后，按第三节的建议把推特源放进单独分类，并调长刷新间隔。如果推特源较多，分批导入。
6. **Twitter token**（可选）：把小号 token 写进 secrets 目录下的 env 文件，之后重新部署才会生效。
