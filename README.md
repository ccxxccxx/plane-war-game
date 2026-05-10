# 飞机大战 - 网页版

一个经典的飞机射击网页小游戏，支持鼠标和触摸控制，包含关卡升级、道具系统和分数记录。

![Game Preview](https://img.shields.io/badge/Platform-Web-blue)
![License](https://img.shields.io/badge/License-MIT-green)

---

## 游戏特性

- **操作简单**：鼠标移动或触摸滑动控制飞机，自动射击
- **关卡系统**：每 500 分升一级，敌机数量和速度递增
- **道具系统**：金色 P 球升级火力，红色 + 球补充生命
- **分数记录**：最高分保存在浏览器本地存储
- **多端适配**：支持桌面端和移动端浏览器

---

## 一键部署（Ubuntu）

在任意 Ubuntu 20.04/22.04/24.04 服务器上执行：

```bash
# 方式一（推荐）：先下载再执行，兼容性最好
curl -Ls https://raw.githubusercontent.com/你的用户名/你的仓库名/main/install.sh -o /tmp/install.sh && bash /tmp/install.sh

# 方式二（部分 VPS 不支持）
sudo bash <(curl -Ls https://raw.githubusercontent.com/你的用户名/你的仓库名/main/install.sh)
```

部署完成后，通过 `http://服务器公网IP:端口` 访问游戏。

---

## 上传到 GitHub 教程

### 第 1 步：注册 GitHub 账号
如果你还没有账号，前往 [github.com](https://github.com) 注册。

### 第 2 步：创建新仓库
1. 登录 GitHub，点击右上角 `+` → **New repository**
2. 填写 Repository name，例如 `plane-war-game`
3. 选择 **Public**（或 Private，但 Private 仓库的 raw 链接需要 token）
4. 勾选 **Add a README file**（可选）
5. 点击 **Create repository**

### 第 3 步：上传文件
#### 方式 A：网页上传（最简单，适合新手）
1. 进入刚创建的仓库页面
2. 点击 **Add file** → **Upload files**
3. 将本地的 `install.sh`、`index.html`、`README.md` 三个文件拖入上传区域
4. 点击 **Commit changes**

#### 方式 B：命令行上传（推荐）
```bash
# 1. 在本地项目文件夹中初始化 git
cd plane-war-game
git init

# 2. 添加远程仓库（将下面的链接换成你实际的仓库地址）
git remote add origin https://github.com/你的用户名/你的仓库名.git

# 3. 添加所有文件并提交
git add install.sh index.html README.md
git commit -m "Initial commit: plane war game with one-click deploy"

# 4. 推送到 GitHub
git branch -M main
git push -u origin main
```

### 第 4 步：获取一键安装链接
上传完成后，你的 `install.sh` 的 raw 链接格式为：

```
https://raw.githubusercontent.com/你的用户名/你的仓库名/main/install.sh
```

> **注意**：请将链接中的 `你的用户名` 和 `你的仓库名` 替换为实际值。

然后你就可以在任何 Ubuntu 服务器上运行：

```bash
sudo bash <(curl -Ls https://raw.githubusercontent.com/你的用户名/你的仓库名/main/install.sh)
```

---

## 手动部署

如果你不想使用一键脚本，也可以手动部署：

```bash
# 1. 安装 Nginx
sudo apt update
sudo apt install -y nginx

# 2. 创建游戏目录
sudo mkdir -p /var/www/plane-war

# 3. 复制游戏文件
sudo cp index.html /var/www/plane-war/

# 4. 创建 Nginx 配置
sudo tee /etc/nginx/sites-available/plane-war << 'EOF'
server {
    listen 8080;
    server_name _;
    root /var/www/plane-war;
    index index.html;
    location / { try_files $uri $uri/ =404; }
}
EOF

# 5. 启用站点
sudo ln -s /etc/nginx/sites-available/plane-war /etc/nginx/sites-enabled/

# 6. 测试并重载
sudo nginx -t
sudo systemctl reload nginx
```

---

## 自定义端口

运行安装脚本时，脚本会提示输入端口，默认是 **8080**。如果 8080 已被占用，你可以选择其他端口（如 3000、8081、18888 等）。

---

## 外网无法访问？

部署成功后，如果外网无法打开游戏，按以下顺序排查：

### 1. 云服务器安全组（最常见）
大多数云服务器（阿里云、腾讯云、AWS、Vultr 等）默认会在**安全组**层面阻断非标准端口。

**解决方法**：
- 登录你的云服务器控制台
- 找到「安全组」或「防火墙」设置
- 添加规则：**入方向**，协议 **TCP**，端口 **你选择的端口**（如 18888），来源 **0.0.0.0/0**
- 保存后等待 1-2 分钟生效

### 2. UFW 防火墙
如果你的服务器开启了 UFW：

```bash
sudo ufw allow 18888/tcp
sudo ufw reload
```

（把 18888 换成你实际使用的端口）

### 3. 确认 Nginx 在监听
```bash
sudo ss -tulnp | grep nginx
```

应该能看到 `0.0.0.0:18888`（或你的端口）在 LISTEN 状态。

### 4. 获取公网IP
```bash
curl http://checkip.amazonaws.com
```

用返回的公网IP + 端口访问，例如 `http://43.128.xxx.xxx:18888`。

---

## 卸载

```bash
sudo bash install.sh --uninstall
```

或通过远程方式卸载：

```bash
sudo bash <(curl -Ls https://raw.githubusercontent.com/你的用户名/你的仓库名/main/install.sh) --uninstall
```

---

## 安全设计说明

本部署脚本遵循以下安全原则：

| 安全措施 | 说明 |
|---------|------|
| **独立端口** | 默认使用 8080 端口，避免与现有 80/443 服务冲突 |
| **独立配置** | 创建独立的 Nginx 虚拟主机配置，不修改默认站点 |
| **配置校验** | 安装前执行 `nginx -t` 测试，失败自动回滚所有更改 |
| **文件隔离** | 游戏文件部署在 `/var/www/plane-war/`，不影响其他服务 |
| **日志分离** | 使用独立的访问/错误日志，不污染系统默认日志 |
| **防火墙感知** | 检测到 UFW 时自动添加放行规则，避免阻断访问 |
| **无破坏性操作** | 不停止、不重启其他服务，不删除用户现有文件 |

---

## 系统要求

- **操作系统**：Ubuntu 20.04 / 22.04 / 24.04
- **权限**：需要 root 或 sudo 权限
- **依赖**：自动安装 Nginx（如未安装）
- **端口**：需要至少一个可用端口（默认 8080）

---

## 文件说明

| 文件 | 说明 |
|------|------|
| `index.html` | 游戏本体，纯前端实现 |
| `install.sh` | 一键部署脚本（自包含，内嵌游戏文件） |
| `README.md` | 项目说明文档 |

---

## 开源协议

MIT License
