#!/bin/bash
#
# 飞机大战 - Ubuntu 一键部署脚本
# 兼容 Ubuntu 20.04 / 22.04 / 24.04
# 用法: sudo bash install.sh
#       sudo bash install.sh --uninstall
#

# ==================== 配置区 ====================
INSTALL_DIR="/var/www/plane-war"
NGINX_AVAILABLE="/etc/nginx/sites-available/plane-war"
NGINX_ENABLED="/etc/nginx/sites-enabled/plane-war"
DEFAULT_PORT=8080
LOG_PREFIX="/var/log/nginx/plane-war"
# ================================================

# 颜色输出
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

info()  { echo -e "${BLUE}[INFO]${NC} $1"; }
ok()    { echo -e "${GREEN}[OK]${NC} $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
err()   { echo -e "${RED}[ERR]${NC} $1"; }

# ==================== 卸载模式 ====================
if [[ "${1:-}" == "--uninstall" || "${1:-}" == "-u" ]]; then
    echo -e "${CYAN}=== 飞机大战卸载程序 ===${NC}"

    if [[ $EUID -ne 0 ]]; then
        err "请使用 sudo 运行卸载"
        exit 1
    fi

    # 停止并删除 systemd 服务（如果存在）
    if systemctl is-active --quiet plane-war 2>/dev/null; then
        info "停止 plane-war 服务..."
        systemctl stop plane-war 2>/dev/null || true
        systemctl disable plane-war 2>/dev/null || true
        rm -f /etc/systemd/system/plane-war.service
        systemctl daemon-reload
    fi

    # 删除 nginx 配置
    if [[ -L "$NGINX_ENABLED" ]]; then
        info "移除 Nginx 站点配置..."
        rm -f "$NGINX_ENABLED"
    fi
    if [[ -f "$NGINX_AVAILABLE" ]]; then
        rm -f "$NGINX_AVAILABLE"
    fi

    # 重载 nginx（如果已安装）
    if command -v nginx &>/dev/null; then
        if nginx -t 2>/dev/null; then
            systemctl reload nginx 2>/dev/null || true
            ok "Nginx 已重载"
        else
            warn "Nginx 配置测试失败，请手动检查"
        fi
    fi

    # 删除游戏文件
    if [[ -d "$INSTALL_DIR" ]]; then
        info "删除游戏文件: $INSTALL_DIR"
        rm -rf "$INSTALL_DIR"
    fi

    # 删除日志
    if [[ -f "${LOG_PREFIX}-access.log" ]]; then
        rm -f "${LOG_PREFIX}-access.log" "${LOG_PREFIX}-error.log"
    fi

    # 清理防火墙规则（UFW）
    if command -v ufw &>/dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
        # 尝试删除相关规则（不报错）
        ufw delete allow plane-war 2>/dev/null || true
    fi

    ok "卸载完成"
    exit 0
fi

# ==================== 安装模式 ====================
echo -e "${CYAN}=== 飞机大战 - Ubuntu 一键部署 ===${NC}\n"

# 1. Root 权限检查
if [[ $EUID -ne 0 ]]; then
    err "请使用 sudo 或 root 用户运行此脚本"
    echo "  sudo bash $0"
    exit 1
fi
ok "Root 权限检查通过"

# 2. 系统兼容性检查
if ! grep -qs "Ubuntu" /etc/os-release 2>/dev/null; then
    warn "此脚本专为 Ubuntu 设计，检测到非 Ubuntu 系统"
    read -rp "是否继续安装? (y/N): " confirm
    [[ "$confirm" =~ ^[Yy]$ ]] || exit 1
else
    UBUNTU_VERSION=$(grep VERSION_ID /etc/os-release | cut -d'"' -f2)
    info "检测到 Ubuntu $UBUNTU_VERSION"
    if [[ "$UBUNTU_VERSION" != "20.04" && "$UBUNTU_VERSION" != "22.04" && "$UBUNTU_VERSION" != "24.04" ]]; then
        warn "未在 Ubuntu 20.04/22.04/24.04 上测试，可能不兼容"
        read -rp "是否继续? (y/N): " confirm
        [[ "$confirm" =~ ^[Yy]$ ]] || exit 1
    fi
fi
ok "系统兼容性检查通过"

# 3. 端口选择与冲突检测
choose_port() {
    local port
    while true; do
        read -rp "请输入要使用的端口 [默认: $DEFAULT_PORT]: " port
        port="${port:-$DEFAULT_PORT}"

        # 验证端口格式
        if ! [[ "$port" =~ ^[0-9]+$ ]] || [[ "$port" -lt 1 ]] || [[ "$port" -gt 65535 ]]; then
            err "无效端口，请输入 1-65535 之间的数字"
            continue
        fi

        # 检测端口占用
        if command -v ss &>/dev/null && ss -tuln | grep -q ":${port} "; then
            warn "端口 $port 已被占用:"
            ss -tulnp | grep ":${port} " || true
            read -rp "是否仍要使用此端口? (y/N): " force
            if [[ "$force" =~ ^[Yy]$ ]]; then
                SELECTED_PORT=$port
                break
            fi
        elif command -v netstat &>/dev/null && netstat -tuln 2>/dev/null | grep -q ":${port} "; then
            warn "端口 $port 已被占用"
            read -rp "是否仍要使用此端口? (y/N): " force
            if [[ "$force" =~ ^[Yy]$ ]]; then
                SELECTED_PORT=$port
                break
            fi
        else
            SELECTED_PORT=$port
            break
        fi
    done
}

choose_port
ok "使用端口: $SELECTED_PORT"

# 4. 安装/检测 Nginx
install_nginx() {
    if command -v nginx &>/dev/null; then
        info "Nginx 已安装: $(nginx -v 2>&1 | head -1)"
        # 确保 nginx 服务存在并可管理
        if ! systemctl is-enabled nginx &>/dev/null 2>&1; then
            systemctl enable nginx 2>/dev/null || warn "无法启用 nginx 开机自启"
        fi
        return 0
    fi

    info "正在安装 Nginx..."
    apt-get update -qq
    if ! apt-get install -y -qq nginx; then
        err "Nginx 安装失败"
        exit 1
    fi
    systemctl enable nginx
    ok "Nginx 安装完成"
}

install_nginx

# 5. 创建部署目录与游戏文件
info "创建游戏文件..."
mkdir -p "$INSTALL_DIR"

# 内嵌游戏文件（单引号 heredoc，不解析变量和命令替换）
cat > "$INSTALL_DIR/index.html" << 'GAME_HTML_EOF'
<!DOCTYPE html>
<html lang="zh-CN">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>飞机大战</title>
    <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        body {
            background: #0a0a1a;
            display: flex;
            justify-content: center;
            align-items: center;
            min-height: 100vh;
            font-family: 'Microsoft YaHei', sans-serif;
            overflow: hidden;
        }
        #gameContainer {
            position: relative;
            width: 480px;
            height: 720px;
            background: linear-gradient(180deg, #0a0a2e 0%, #1a1a4e 50%, #0a0a2e 100%);
            border: 2px solid #333;
            border-radius: 8px;
            overflow: hidden;
        }
        #gameCanvas { display: block; }
        #ui {
            position: absolute; top: 0; left: 0; width: 100%;
            padding: 10px 20px; display: flex;
            justify-content: space-between; color: #fff;
            font-size: 16px; z-index: 10; pointer-events: none;
        }
        #ui .score { color: #ffd700; }
        #ui .lives { color: #ff4444; }
        #ui .level { color: #44ff44; }
        #startScreen, #gameOverScreen {
            position: absolute; top: 0; left: 0;
            width: 100%; height: 100%;
            display: flex; flex-direction: column;
            justify-content: center; align-items: center;
            background: rgba(0,0,0,0.85); z-index: 20; color: #fff;
        }
        #startScreen h1, #gameOverScreen h1 {
            font-size: 48px; margin-bottom: 20px;
            text-shadow: 0 0 20px rgba(255,255,255,0.5);
            background: linear-gradient(90deg, #ff6b6b, #ffd93d, #6bcf7f, #4d96ff);
            -webkit-background-clip: text;
            -webkit-text-fill-color: transparent;
            background-clip: text;
        }
        #gameOverScreen .final-score { font-size: 24px; margin-bottom: 10px; color: #ffd700; }
        #gameOverScreen .high-score { font-size: 18px; margin-bottom: 30px; color: #aaa; }
        .btn {
            padding: 15px 50px; font-size: 20px;
            border: 2px solid #4d96ff; background: transparent;
            color: #4d96ff; border-radius: 30px; cursor: pointer;
            transition: all 0.3s; font-family: inherit;
        }
        .btn:hover {
            background: #4d96ff; color: #fff;
            box-shadow: 0 0 20px rgba(77,150,255,0.5);
        }
        .controls-info { margin-top: 30px; text-align: center; color: #888; font-size: 14px; line-height: 1.8; }
        .hidden { display: none !important; }
    </style>
</head>
<body>
    <div id="gameContainer">
        <canvas id="gameCanvas" width="480" height="720"></canvas>
        <div id="ui">
            <span class="score">得分: <span id="scoreVal">0</span></span>
            <span class="level">关卡: <span id="levelVal">1</span></span>
            <span class="lives">生命: <span id="livesVal">3</span></span>
        </div>
        <div id="startScreen">
            <h1>飞机大战</h1>
            <button class="btn" id="startBtn">开始游戏</button>
            <div class="controls-info">
                <p>鼠标移动 / 触摸滑动：控制飞机移动</p>
                <p>自动射击，躲避敌机，击毁敌人！</p>
            </div>
        </div>
        <div id="gameOverScreen" class="hidden">
            <h1>游戏结束</h1>
            <p class="final-score">最终得分: <span id="finalScore">0</span></p>
            <p class="high-score">最高记录: <span id="highScore">0</span></p>
            <button class="btn" id="restartBtn">重新开始</button>
        </div>
    </div>
    <script>
        const canvas = document.getElementById('gameCanvas');
        const ctx = canvas.getContext('2d');
        const scoreVal = document.getElementById('scoreVal');
        const levelVal = document.getElementById('levelVal');
        const livesVal = document.getElementById('livesVal');
        const startScreen = document.getElementById('startScreen');
        const gameOverScreen = document.getElementById('gameOverScreen');
        const finalScore = document.getElementById('finalScore');
        const highScore = document.getElementById('highScore');

        let gameState = 'start', score = 0, level = 1, lives = 3;
        let highScoreVal = localStorage.getItem('planeWarHighScore') || 0;
        let player, bullets = [], enemies = [], particles = [], powerUps = [], stars = [];
        let lastTime = 0, enemySpawnTimer = 0, powerUpSpawnTimer = 0;

        class Player {
            constructor() {
                this.x = canvas.width / 2; this.y = canvas.height - 100;
                this.width = 50; this.height = 60;
                this.shootTimer = 0; this.shootInterval = 0.15;
                this.powerLevel = 1; this.invincible = false; this.invincibleTimer = 0;
            }
            update(dt) {
                this.x = Math.max(this.width/2, Math.min(canvas.width - this.width/2, this.x));
                this.y = Math.max(this.height/2, Math.min(canvas.height - this.height/2, this.y));
                this.shootTimer += dt;
                if (this.shootTimer >= this.shootInterval) { this.shoot(); this.shootTimer = 0; }
                if (this.invincible) { this.invincibleTimer -= dt; if (this.invincibleTimer <= 0) this.invincible = false; }
            }
            shoot() {
                if (this.powerLevel === 1) bullets.push(new Bullet(this.x, this.y - this.height/2, 0, -10, 1));
                else if (this.powerLevel === 2) {
                    bullets.push(new Bullet(this.x - 10, this.y - this.height/2, 0, -10, 1));
                    bullets.push(new Bullet(this.x + 10, this.y - this.height/2, 0, -10, 1));
                } else {
                    bullets.push(new Bullet(this.x, this.y - this.height/2, 0, -12, 1.5));
                    bullets.push(new Bullet(this.x - 15, this.y - this.height/2, -2, -10, 1));
                    bullets.push(new Bullet(this.x + 15, this.y - this.height/2, 2, -10, 1));
                }
            }
            draw() {
                ctx.save();
                if (this.invincible && Math.floor(Date.now() / 100) % 2 === 0) ctx.globalAlpha = 0.5;
                ctx.fillStyle = '#4d96ff';
                ctx.beginPath();
                ctx.moveTo(this.x, this.y - this.height/2);
                ctx.lineTo(this.x - this.width/2, this.y + this.height/2);
                ctx.lineTo(this.x, this.y + this.height/4);
                ctx.lineTo(this.x + this.width/2, this.y + this.height/2);
                ctx.closePath(); ctx.fill();
                ctx.fillStyle = '#357abd';
                ctx.beginPath();
                ctx.moveTo(this.x - this.width/2, this.y);
                ctx.lineTo(this.x - this.width, this.y + this.height/3);
                ctx.lineTo(this.x - this.width/2, this.y + this.height/4);
                ctx.closePath(); ctx.fill();
                ctx.beginPath();
                ctx.moveTo(this.x + this.width/2, this.y);
                ctx.lineTo(this.x + this.width, this.y + this.height/3);
                ctx.lineTo(this.x + this.width/2, this.y + this.height/4);
                ctx.closePath(); ctx.fill();
                ctx.fillStyle = '#88ccff';
                ctx.beginPath();
                ctx.ellipse(this.x, this.y - this.height/6, 8, 12, 0, 0, Math.PI * 2);
                ctx.fill();
                const flameHeight = 15 + Math.random() * 10;
                ctx.fillStyle = '#ff6b35';
                ctx.beginPath();
                ctx.moveTo(this.x - 8, this.y + this.height/4);
                ctx.lineTo(this.x, this.y + this.height/4 + flameHeight);
                ctx.lineTo(this.x + 8, this.y + this.height/4);
                ctx.closePath(); ctx.fill();
                ctx.restore();
            }
        }

        class Bullet {
            constructor(x, y, vx, vy, damage) {
                this.x = x; this.y = y; this.vx = vx; this.vy = vy;
                this.damage = damage; this.width = 4; this.height = 12;
            }
            update() { this.x += this.vx; this.y += this.vy; }
            draw() {
                ctx.fillStyle = '#ffd700';
                ctx.shadowBlur = 10; ctx.shadowColor = '#ffd700';
                ctx.fillRect(this.x - this.width/2, this.y - this.height/2, this.width, this.height);
                ctx.shadowBlur = 0;
            }
            isOffScreen() { return this.y < -this.height || this.x < 0 || this.x > canvas.width; }
        }

        class Enemy {
            constructor(type) {
                this.type = type; this.x = Math.random() * (canvas.width - 60) + 30; this.y = -40;
                this.markedForDeletion = false;
                if (type === 1) { this.width = 40; this.height = 40; this.hp = 1; this.speed = 2 + Math.random() * 2; this.score = 10; }
                else if (type === 2) { this.width = 50; this.height = 50; this.hp = 3; this.speed = 1.5 + Math.random() * 1.5; this.score = 30; }
                else { this.width = 70; this.height = 60; this.hp = 8; this.speed = 1 + Math.random(); this.score = 100; }
            }
            update() {
                this.y += this.speed;
                if (this.type === 2) this.x += Math.sin(this.y * 0.02) * 2;
                if (this.y > canvas.height + this.height) this.markedForDeletion = true;
            }
            draw() {
                if (this.type === 1) {
                    ctx.fillStyle = '#ff6b6b';
                    ctx.beginPath();
                    ctx.moveTo(this.x, this.y + this.height/2);
                    ctx.lineTo(this.x - this.width/2, this.y - this.height/2);
                    ctx.lineTo(this.x + this.width/2, this.y - this.height/2);
                    ctx.closePath(); ctx.fill();
                } else if (this.type === 2) {
                    ctx.fillStyle = '#ff8c42';
                    ctx.beginPath();
                    ctx.ellipse(this.x, this.y, this.width/2, this.height/2, 0, 0, Math.PI * 2);
                    ctx.fill();
                    ctx.fillStyle = '#ff6b6b';
                    ctx.beginPath();
                    ctx.moveTo(this.x, this.y + this.height/2);
                    ctx.lineTo(this.x - this.width/3, this.y);
                    ctx.lineTo(this.x + this.width/3, this.y);
                    ctx.closePath(); ctx.fill();
                } else {
                    ctx.fillStyle = '#c0392b';
                    ctx.beginPath();
                    ctx.moveTo(this.x, this.y - this.height/2);
                    ctx.lineTo(this.x + this.width/2, this.y);
                    ctx.lineTo(this.x + this.width/3, this.y + this.height/2);
                    ctx.lineTo(this.x - this.width/3, this.y + this.height/2);
                    ctx.lineTo(this.x - this.width/2, this.y);
                    ctx.closePath(); ctx.fill();
                    ctx.fillStyle = '#e74c3c';
                    ctx.beginPath(); ctx.arc(this.x, this.y, 15, 0, Math.PI * 2); ctx.fill();
                }
            }
        }

        class PowerUp {
            constructor(x, y) {
                this.x = x; this.y = y; this.type = Math.random() < 0.7 ? 'power' : 'life';
                this.radius = 15; this.speed = 2; this.markedForDeletion = false;
            }
            update() { this.y += this.speed; if (this.y > canvas.height + this.radius) this.markedForDeletion = true; }
            draw() {
                ctx.save();
                if (this.type === 'power') {
                    ctx.fillStyle = '#ffd700'; ctx.shadowBlur = 15; ctx.shadowColor = '#ffd700';
                    ctx.beginPath(); ctx.arc(this.x, this.y, this.radius, 0, Math.PI * 2); ctx.fill();
                    ctx.fillStyle = '#000'; ctx.font = 'bold 16px Arial';
                    ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillText('P', this.x, this.y);
                } else {
                    ctx.fillStyle = '#ff4444'; ctx.shadowBlur = 15; ctx.shadowColor = '#ff4444';
                    ctx.beginPath(); ctx.arc(this.x, this.y, this.radius, 0, Math.PI * 2); ctx.fill();
                    ctx.fillStyle = '#fff'; ctx.font = 'bold 16px Arial';
                    ctx.textAlign = 'center'; ctx.textBaseline = 'middle'; ctx.fillText('+', this.x, this.y);
                }
                ctx.restore();
            }
        }

        class Particle {
            constructor(x, y, color) {
                this.x = x; this.y = y;
                this.vx = (Math.random() - 0.5) * 8; this.vy = (Math.random() - 0.5) * 8;
                this.life = 1; this.decay = 0.02 + Math.random() * 0.03;
                this.color = color; this.size = 2 + Math.random() * 4;
            }
            update() { this.x += this.vx; this.y += this.vy; this.life -= this.decay; this.size *= 0.98; }
            draw() { ctx.save(); ctx.globalAlpha = this.life; ctx.fillStyle = this.color; ctx.beginPath(); ctx.arc(this.x, this.y, this.size, 0, Math.PI * 2); ctx.fill(); ctx.restore(); }
        }

        class Star {
            constructor() {
                this.x = Math.random() * canvas.width; this.y = Math.random() * canvas.height;
                this.size = Math.random() * 2 + 0.5; this.speed = this.size * 0.5; this.brightness = Math.random();
            }
            update() { this.y += this.speed; if (this.y > canvas.height) { this.y = 0; this.x = Math.random() * canvas.width; } this.brightness += 0.02; }
            draw() { ctx.fillStyle = `rgba(255,255,255,${0.3 + Math.sin(this.brightness) * 0.7})`; ctx.fillRect(this.x, this.y, this.size, this.size); }
        }

        function initStars() { stars = []; for (let i = 0; i < 100; i++) stars.push(new Star()); }
        function createExplosion(x, y, color, count = 15) { for (let i = 0; i < count; i++) particles.push(new Particle(x, y, color)); }

        function checkCollision(a, b) {
            return Math.abs(a.x - b.x) < (a.width + b.width) / 2 && Math.abs(a.y - b.y) < (a.height + b.height) / 2;
        }
        function checkCircleCollision(x1, y1, r1, x2, y2, r2) {
            const dx = x1 - x2, dy = y1 - y2;
            return Math.sqrt(dx * dx + dy * dy) < r1 + r2;
        }

        function spawnEnemy() {
            enemySpawnTimer += 1/60;
            const spawnInterval = Math.max(0.5, 1.5 - level * 0.1);
            if (enemySpawnTimer >= spawnInterval) {
                enemySpawnTimer = 0;
                const rand = Math.random(); let type = 1;
                if (rand < 0.15 + level * 0.02) type = 3;
                else if (rand < 0.4 + level * 0.03) type = 2;
                enemies.push(new Enemy(type));
            }
        }

        function spawnPowerUp() {
            powerUpSpawnTimer += 1/60;
            if (powerUpSpawnTimer >= 15) {
                powerUpSpawnTimer = 0;
                powerUps.push(new PowerUp(Math.random() * (canvas.width - 40) + 20, -20));
            }
        }

        function updateUI() { scoreVal.textContent = score; levelVal.textContent = level; livesVal.textContent = lives; }

        function gameLoop() {
            if (gameState !== 'playing') return;
            requestAnimationFrame(gameLoop);
            ctx.clearRect(0, 0, canvas.width, canvas.height);
            stars.forEach(s => { s.update(); s.draw(); });
            player.update(1/60); player.draw();
            bullets = bullets.filter(b => { b.update(); b.draw(); return !b.isOffScreen(); });
            spawnEnemy();
            enemies = enemies.filter(e => {
                e.update(); e.draw();
                bullets.forEach(b => {
                    if (!b.markedForDeletion && checkCollision(b, e)) {
                        b.markedForDeletion = true; e.hp -= b.damage;
                        if (e.hp <= 0) {
                            e.markedForDeletion = true; score += e.score;
                            createExplosion(e.x, e.y, '#ff6b6b', e.type === 3 ? 30 : 15);
                            const newLevel = Math.floor(score / 500) + 1;
                            if (newLevel > level) level = newLevel;
                        }
                    }
                });
                if (!e.markedForDeletion && !player.invincible && checkCollision(e, player)) {
                    e.markedForDeletion = true; lives--;
                    player.invincible = true; player.invincibleTimer = 2;
                    createExplosion(e.x, e.y, '#ff6b6b', 20);
                    createExplosion(player.x, player.y, '#4d96ff', 20);
                    if (lives <= 0) { gameOver(); return false; }
                }
                return !e.markedForDeletion && e.y <= canvas.height + e.height;
            });
            bullets = bullets.filter(b => !b.markedForDeletion);
            spawnPowerUp();
            powerUps = powerUps.filter(p => {
                p.update(); p.draw();
                if (checkCircleCollision(p.x, p.y, p.radius, player.x, player.y, 20)) {
                    if (p.type === 'power') player.powerLevel = Math.min(player.powerLevel + 1, 3);
                    else lives = Math.min(lives + 1, 5);
                    return false;
                }
                return !p.markedForDeletion;
            });
            particles = particles.filter(p => { p.update(); p.draw(); return p.life > 0; });
            updateUI();
        }

        function gameOver() {
            gameState = 'gameover';
            if (score > highScoreVal) {
                highScoreVal = score;
                localStorage.setItem('planeWarHighScore', highScoreVal);
            }
            finalScore.textContent = score; highScore.textContent = highScoreVal;
            gameOverScreen.classList.remove('hidden');
        }

        function startGame() {
            gameState = 'playing'; score = 0; level = 1; lives = 3;
            player = new Player(); bullets = []; enemies = []; particles = []; powerUps = [];
            enemySpawnTimer = 0; powerUpSpawnTimer = 0;
            startScreen.classList.add('hidden'); gameOverScreen.classList.add('hidden');
            initStars(); updateUI(); gameLoop();
        }

        canvas.addEventListener('mousemove', e => {
            if (gameState !== 'playing' || !player) return;
            const rect = canvas.getBoundingClientRect();
            player.x = (e.clientX - rect.left) * (canvas.width / rect.width);
            player.y = (e.clientY - rect.top) * (canvas.height / rect.height);
        });
        canvas.addEventListener('touchmove', e => {
            if (gameState !== 'playing' || !player) return;
            e.preventDefault();
            const rect = canvas.getBoundingClientRect(), t = e.touches[0];
            player.x = (t.clientX - rect.left) * (canvas.width / rect.width);
            player.y = (t.clientY - rect.top) * (canvas.height / rect.height);
        }, { passive: false });
        document.getElementById('startBtn').addEventListener('click', startGame);
        document.getElementById('restartBtn').addEventListener('click', startGame);
        initStars();
        ctx.clearRect(0, 0, canvas.width, canvas.height);
        stars.forEach(s => s.draw());
    </script>
</body>
</html>
GAME_HTML_EOF

chown -R www-data:www-data "$INSTALL_DIR"
chmod -R 755 "$INSTALL_DIR"
ok "游戏文件已写入: $INSTALL_DIR/index.html"

# 6. 创建 Nginx 配置（完全独立，不影响现有站点）
info "创建 Nginx 虚拟主机配置..."

NGINX_CONF_BODY="server {
    listen 0.0.0.0:${SELECTED_PORT};
    server_name _;

    root ${INSTALL_DIR};
    index index.html;

    location / {
        try_files \$uri \$uri/ =404;
    }

    # 安全响应头
    add_header X-Frame-Options \"SAMEORIGIN\" always;
    add_header X-Content-Type-Options \"nosniff\" always;
    add_header X-XSS-Protection \"1; mode=block\" always;
    add_header Referrer-Policy \"strict-origin-when-cross-origin\" always;

    # 禁用敏感文件访问
    location ~ /\. {
        deny all;
        return 404;
    }

    # 独立日志，不污染默认日志
    access_log ${LOG_PREFIX}-access.log;
    error_log  ${LOG_PREFIX}-error.log;
}"

echo "$NGINX_CONF_BODY" > "$NGINX_AVAILABLE"

# 启用站点（兼容不同 nginx 目录结构）
if [[ -d "/etc/nginx/sites-enabled" ]]; then
    # Ubuntu/Debian 默认结构
    ln -sf "$NGINX_AVAILABLE" "$NGINX_ENABLED"
else
    # 备用：直接 include 到 nginx.conf
    if ! grep -q "plane-war" /etc/nginx/nginx.conf 2>/dev/null; then
        # 在 http 块末尾添加 include（简单方案）
        # 这种场景很少见，仅作兜底
        sed -i '/http {/,/}/ { /}/i\    include '"$NGINX_AVAILABLE"';\n}' /etc/nginx/nginx.conf 2>/dev/null || {
            warn "无法自动配置 nginx，请手动将以下配置加入 nginx.conf:"
            echo "$NGINX_CONF_BODY"
        }
    fi
fi

ok "Nginx 配置已创建: $NGINX_AVAILABLE"

# 7. 测试并重载 Nginx（失败自动回滚）
info "测试 Nginx 配置..."
if nginx -t 2>/dev/null; then
    systemctl reload nginx
    ok "Nginx 配置测试通过，服务已重载"
else
    err "Nginx 配置测试失败，执行回滚..."
    rm -f "$NGINX_ENABLED"
    rm -f "$NGINX_AVAILABLE"
    rm -rf "$INSTALL_DIR"
    systemctl reload nginx 2>/dev/null || true
    err "已回滚所有更改，请检查错误信息后重试"
    exit 1
fi

# 8. 防火墙配置（UFW）
if command -v ufw &>/dev/null && ufw status 2>/dev/null | grep -q "Status: active"; then
    info "检测到 UFW 防火墙，正在放行端口 ${SELECTED_PORT}..."
    ufw allow "${SELECTED_PORT}/tcp" comment "Plane War Game" >/dev/null 2>&1 || true
    ok "防火墙规则已添加"
fi

# 9. 输出结果
# 优先尝试获取公网IP
PUBLIC_IP=$(curl -s --max-time 5 http://checkip.amazonaws.com 2>/dev/null || \
            curl -s --max-time 5 http://ifconfig.me 2>/dev/null || \
            curl -s --max-time 5 http://api.ipify.org 2>/dev/null || \
            echo "")
LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "")

echo ""
echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}    飞机大战部署成功！${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

if [[ -n "$PUBLIC_IP" ]]; then
    echo -e "  公网地址: ${CYAN}http://${PUBLIC_IP}:${SELECTED_PORT}${NC}"
fi
if [[ -n "$LOCAL_IP" ]]; then
    echo -e "  内网地址: ${CYAN}http://${LOCAL_IP}:${SELECTED_PORT}${NC}"
fi

echo -e "  本地访问: ${CYAN}http://localhost:${SELECTED_PORT}${NC}"
echo ""
echo -e "  文件位置: ${YELLOW}${INSTALL_DIR}${NC}"
echo -e "  Nginx 配置: ${YELLOW}${NGINX_AVAILABLE}${NC}"
echo -e "  访问日志: ${YELLOW}${LOG_PREFIX}-access.log${NC}"
echo -e "  错误日志: ${YELLOW}${LOG_PREFIX}-error.log${NC}"
echo ""

# 安全组/防火墙排查提示
echo -e "  ${YELLOW}【重要】如果外网无法访问，请检查：${NC}"
echo -e "  1. 云服务器安全组：放行 TCP ${SELECTED_PORT} 端口"
echo -e "  2. UFW 防火墙：sudo ufw allow ${SELECTED_PORT}/tcp"
echo -e "  3. 服务器公网IP：curl http://checkip.amazonaws.com"
echo ""
echo -e "  ${YELLOW}卸载命令:${NC}"
echo -e "  ${CYAN}sudo bash install.sh --uninstall${NC}"
echo -e "  ${CYAN}sudo bash -c \"\$(curl -Ls https://raw.githubusercontent.com/YOUR_USER/YOUR_REPO/main/install.sh)\" -- --uninstall${NC}"
echo ""
echo -e "${GREEN}========================================${NC}"
