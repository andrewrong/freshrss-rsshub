# FreshRSS 接入文档（给其他系统用）

本文说明外部系统（AI 流程、笔记、归档等）如何统一接入本项目的 FreshRSS，重点是**读取用户收藏（⭐ star）的文章并回写处理状态**。

所有接入都走 FreshRSS 自带的 **Google Reader 兼容 API**（`/api/greader.php`）。NetNewsWire 用的就是这套接口，所以客户端里点的 star、已读状态，和外部系统看到的是同一份数据。

> 本文依据 FreshRSS 1.30 系列的 `p/api/greader.php` 源码编写。升级 FreshRSS 镜像后，用第八节的冒烟测试确认一遍。
>
> 不要直接读写 FreshRSS 的数据库或数据目录。数据库结构会随升级变化，而且绕过 API 写入会和客户端同步冲突。

---

## 一、地址与网络

| 调用方在哪里 | Base URL |
| :--- | :--- |
| 同一台宿主机上的进程 | `http://127.0.0.1:28130/api/greader.php` |
| 同一台宿主机上的其他容器 | `http://host.docker.internal/api/greader.php`，端口同为 28130（FreshRSS 只监听宿主机 127.0.0.1，容器能否经 host.docker.internal 访问取决于 Docker 实现；接入前先用 `user-info` 验证） |
| tailnet 里的其他设备 | `https://<tailnet 主机名，端口 28130>/api/greader.php` |

- FreshRSS 不对公网开放，tailnet 之外无法访问。
- 下文的路径都相对于 Base URL，例如 `/reader/api/0/token` 的完整地址是 `<Base URL>/reader/api/0/token`。

## 二、认证

### 1. 凭据

- **用户名**：FreshRSS 登录用户名。
- **API 密码**：在 FreshRSS 的 设置 → 账户 → API 管理 中设置，**不是网页登录密码**。
- 凭据放在调用方自己的 secrets 里（环境变量 `FRESHRSS_USER`、`FRESHRSS_API_PASSWORD`），不要写进代码仓库或日志。

### 2. 登录拿 Auth token

```bash
curl -s -X POST "$BASE/accounts/ClientLogin" \
  --data-urlencode "Email=$FRESHRSS_USER" \
  --data-urlencode "Passwd=$FRESHRSS_API_PASSWORD"
```

返回纯文本：

```
SID=<user>/<hash>
LSID=null
Auth=<user>/<hash>
```

取 `Auth=` 后面的值。之后每个请求都带请求头：

```
Authorization: GoogleLogin auth=<Auth 的值>
```

- 必须用 **POST**。用 GET 传密码会被 FreshRSS 记录警告，密码也可能出现在日志里。
- 这个 token **不会过期**，只有 API 密码被修改后才会失效。可以缓存，收到 401 时再重新登录。
- 修改 API 密码会让**所有**客户端（包括 NetNewsWire）都需要重新登录。

### 3. 写操作还需要 T token

修改状态（加标签、取消收藏、标为已读）的 POST 请求，还要在表单里带 `T=<写 token>`：

```bash
T=$(curl -s -H "Authorization: GoogleLogin auth=$AUTH" "$BASE/reader/api/0/token")
```

## 三、常用接口

| 用途 | 方法与路径 | 说明 |
| :--- | :--- | :--- |
| 检查连通 | `GET /reader/api/0/user-info` | 返回当前用户信息 |
| 订阅列表 | `GET /reader/api/0/subscription/list?output=json` | 所有订阅源和它们的分类 |
| 分类与标签列表 | `GET /reader/api/0/tag/list?output=json` | |
| **收藏文章（含全文）** | `GET /reader/api/0/stream/contents/user/-/state/com.google/starred` | 主要接口，见第四节 |
| 某个标签下的文章 | `GET /reader/api/0/stream/contents/user/-/label/<标签名>` | 标签名需要 URL 编码 |
| 只取收藏文章的 ID | `GET /reader/api/0/stream/items/ids?s=user/-/state/com.google/starred&n=1000` | 适合先比对再取内容 |
| 按 ID 取文章内容 | `POST /reader/api/0/stream/items/contents`，表单 `i=<id>`（可以重复） | |
| 改状态 / 打标签 | `POST /reader/api/0/edit-tag`，表单 `i`、`a`、`r`、`T` | 见第五节 |

### stream/contents 的查询参数

| 参数 | 含义 | 默认 |
| :--- | :--- | :--- |
| `n` | 每页条数 | 20 |
| `r` | 排序：`d` 新到旧，`o` 旧到新 | `d` |
| `c` | 翻页用的 continuation，取上一页响应里的 `continuation` 字段 | 无 |
| `xt` | 排除某个状态：`user/-/state/com.google/read`、`.../unread`、`.../starred` | 无 |
| `it` | 只要某个状态，取值同上 | 无 |
| `ot` / `nt` | 按文章日期过滤的起止时间（Unix 秒） | 无 |

注意：`ot` / `nt` 比较的是文章日期和订阅源给的修改时间，**不是“点 star 的时间”**。FreshRSS 内部只记录“最后一次用户操作时间”，标已读也会更新它，而 API 不提供按这个时间过滤。所以“哪些是新收藏、还没处理”要用第五节的标签约定来判断，不要靠时间过滤。

## 四、返回格式（每篇文章）

```json
{
  "id": "tag:google.com,2005:reader/item/0006b22a6eb8de32",
  "crawlTimeMsec": "1797433068866",
  "timestampUsec": "1797433068866557",
  "published": 1797433000,
  "title": "文章标题",
  "canonical": [{ "href": "https://原文链接" }],
  "alternate": [{ "href": "https://原文链接" }],
  "summary": { "content": "<p>正文 HTML（最多约 500 KB）</p>" },
  "author": "作者",
  "origin": { "streamId": "feed/25", "title": "订阅源名称", "htmlUrl": "https://站点" },
  "categories": [
    "user/-/state/com.google/reading-list",
    "user/-/label/技术 · AI",
    "user/-/state/com.google/read",
    "user/-/state/com.google/starred",
    "user/-/label/ai-done"
  ],
  "enclosure": [{ "href": "https://图片或音视频", "type": "image/jpeg" }]
}
```

- **`id`** 是文章的唯一标识，回写状态时用它。
- **`summary.content`** 是订阅源提供的正文，HTML 格式。对于只输出摘要的源，内容可能不完整，需要全文就自己去抓 `canonical[0].href`。
- **`categories`** 里同时包含分类、状态（已读 / 收藏）和自定义标签，靠前缀区分：
  - `user/-/state/com.google/...` 是状态。
  - `user/-/label/...` 是分类或标签。
- 有更多数据时，响应顶层会带 `"continuation": "<值>"`，用它作为下一页的 `c` 参数。

## 五、推荐的统一接入方式：收藏 → 处理 → 打标签

所有外部系统都按同一个约定处理，避免重复处理或互相干扰：

1. **拉取**：分页读取 `stream/contents/user/-/state/com.google/starred`，直到没有 `continuation`。
2. **过滤**：跳过 `categories` 里已经有 `user/-/label/<系统名>-done` 的文章，例如 `user/-/label/ai-done`。
3. **处理**：总结、入库、写笔记等。用文章 `id` 做幂等键。
4. **回写**：处理成功后打上完成标签：
   ```bash
   curl -s -X POST "$BASE/reader/api/0/edit-tag" \
     -H "Authorization: GoogleLogin auth=$AUTH" \
     --data-urlencode "i=$ITEM_ID" \
     --data-urlencode "a=user/-/label/ai-done" \
     --data-urlencode "T=$T"
   ```
   返回 `OK` 表示成功。标签不存在时会自动创建。
5. **失败时不打标签**，下一轮会自动重试。

**约定：**
- **完成标签命名**为 `<系统名>-done`，例如 `ai-done`、`obsidian-done`。每个系统只管自己的标签，多个系统可以同时处理同一篇收藏。
- **默认不取消收藏**：star 是用户自己的标记，留着方便回看。只有用户明确要求“处理完就移出收藏”时，才在同一个请求里加上 `r=user/-/state/com.google/starred`。
- **轮询频率**：建议 10～30 分钟一次。收藏是用户手动操作，不需要更频繁。
- **只读也能用**：如果某个系统只读不写，就自己记录已处理的 `id`，不要调用 `edit-tag`。

### edit-tag 支持的操作

| 表单参数 | 取值 | 效果 |
| :--- | :--- | :--- |
| `a=` | `user/-/state/com.google/starred` | 加收藏 |
| `r=` | `user/-/state/com.google/starred` | 取消收藏 |
| `a=` | `user/-/state/com.google/read` | 标为已读 |
| `r=` | `user/-/state/com.google/read` | 标为未读 |
| `a=` | `user/-/label/<名称>` | 打标签（没有就自动创建） |
| `r=` | `user/-/label/<名称>` | 去掉标签 |

`i` 可以在一次请求里重复多个，用来批量操作。它可以是长格式 `tag:google.com,2005:reader/item/<16 位十六进制>`，也可以是十进制数字。

## 六、最小可运行示例（Python，只用标准库）

```python
import json, os, urllib.parse, urllib.request

BASE = os.environ.get("FRESHRSS_BASE", "http://127.0.0.1:28130/api/greader.php")
DONE = "user/-/label/ai-done"

def call(path, data=None, auth=None):
    req = urllib.request.Request(BASE + path, data=urllib.parse.urlencode(data, doseq=True).encode() if data else None)
    if auth:
        req.add_header("Authorization", "GoogleLogin auth=" + auth)
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read().decode()

def login():
    body = call("/accounts/ClientLogin", {"Email": os.environ["FRESHRSS_USER"], "Passwd": os.environ["FRESHRSS_API_PASSWORD"]})
    return next(l[5:] for l in body.splitlines() if l.startswith("Auth="))

def starred(auth):
    c = ""
    while True:
        page = json.loads(call("/reader/api/0/stream/contents/user/-/state/com.google/starred?n=50" + (f"&c={c}" if c else ""), auth=auth))
        yield from page["items"]
        c = page.get("continuation")
        if not c:
            return

def mark_done(auth, token, item_id):
    assert call("/reader/api/0/edit-tag", {"i": item_id, "a": DONE, "T": token}, auth=auth).strip() == "OK"

auth = login()
token = call("/reader/api/0/token", auth=auth).strip()
for item in starred(auth):
    if DONE in item.get("categories", []):
        continue
    url = item["canonical"][0]["href"]
    html = item.get("summary", {}).get("content", "")
    # ... 在这里交给 AI 处理 item["title"], url, html ...
    mark_done(auth, token, item["id"])
```

## 七、错误与排查

| 现象 | 原因 |
| :--- | :--- |
| `503` | FreshRSS 没开启 API：设置 → 认证 → 允许 API 访问 |
| `401 Unauthorized` | 用户名或 API 密码错误，或者 API 密码已被修改，需要重新登录 |
| `400 Bad Request` | 用户名格式不对，或者路径写错 |
| edit-tag 没有生效 | 漏了 `T`，或者 `T` 是在修改 API 密码之前取的 |
| 收藏里有文章，但接口返回空 | 检查 `xt` / `it` 参数是否把它们过滤掉了 |

运维侧可以在 FreshRSS 的访问日志里看到每次 API 请求的路径和状态码，但看不到请求内容。

## 八、冒烟测试（接入前或升级后跑一次）

在宿主机上执行。凭据从环境变量读取，不要粘贴到聊天或日志里：

```bash
BASE=http://127.0.0.1:28130/api/greader.php
AUTH=$(curl -s -X POST "$BASE/accounts/ClientLogin" --data-urlencode "Email=$FRESHRSS_USER" --data-urlencode "Passwd=$FRESHRSS_API_PASSWORD" | sed -n 's/^Auth=//p')
H="Authorization: GoogleLogin auth=$AUTH"
curl -s -o /dev/null -w 'user-info %{http_code}\n' -H "$H" "$BASE/reader/api/0/user-info"
ID=$(curl -s -H "$H" "$BASE/reader/api/0/stream/contents/user/-/state/com.google/starred?n=1" | python3 -c 'import json,sys; i=json.load(sys.stdin)["items"]; print(i[0]["id"] if i else "")')
echo "starred item: ${ID:-<没有收藏，先在客户端收藏一篇>}"
T=$(curl -s -H "$H" "$BASE/reader/api/0/token")
curl -s -X POST -H "$H" "$BASE/reader/api/0/edit-tag" --data-urlencode "i=$ID" --data-urlencode "a=user/-/label/test-done" --data-urlencode "T=$T"; echo
curl -s -X POST -H "$H" "$BASE/reader/api/0/edit-tag" --data-urlencode "i=$ID" --data-urlencode "r=user/-/label/test-done" --data-urlencode "T=$T"; echo
```

预期：`user-info 200`，打印出一篇收藏文章的 id，最后两行都输出 `OK`。
