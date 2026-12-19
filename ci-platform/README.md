# 通用 Docker 构建发布平台

这是一条集中维护的 Pipeline。普通无状态项目只需要根目录 Dockerfile，以及 Jenkins 页面上的项目参数和环境配置。生产节点只安装一次受限的部署程序；不再为每个项目安装 shell 脚本或修改 sudoers。

## 1. 节点初始化（仅首次）

Jenkins 的构建节点保留 `mac-build` 标签；部署节点使用 `deploy dev` 或 `deploy prod` 两个标签，并配置 Agent（Java、Docker、Compose）。构建平台目前固定为 linux/amd64，支持现有 Mac Docker 和 zane4j。DEV Agent 需有 Python 3.6+ 与 Docker 权限，无需 sudo；PROD Agent 需由管理员初始化。

在 Mac 检查 Jenkins 容器：

```bash
cd ~/Downloads/Docker/jenkins
docker exec jenkins python3 --version
docker exec jenkins docker buildx version
docker exec jenkins docker compose version
```

如果 Python 缺失，在 Jenkins 自定义 Dockerfile 的 apt-get install 列表添加 python3，然后 `docker compose up -d --build`。如果 DEV 是独立 Agent，则在该 Agent 上检查 Python。保留 Jenkins data 挂载。

从 Mac 下载此仓库（如果已有 checkout，则更新到包含 ci-platform 的版本）：

```bash
cd ~/Downloads
git clone https://github.com/zane4j/jenkins-springboot-demo.git jenkins-delivery
cd jenkins-delivery/ci-platform
ssh root@zane4j.com 'install -d -m 700 /root/jenkins-universal-setup'
scp jenkins-deploy install-agent.sh root@zane4j.com:/root/jenkins-universal-setup/
ssh root@zane4j.com 'bash /root/jenkins-universal-setup/install-agent.sh deploy'
ssh root@zane4j.com 'sudo -u deploy sudo -n /usr/local/sbin/jenkins-deploy PROD zane4j-website --check' < configs/zane4j-website-prod.json
```

期望最后一行 DEPLOY CHECK OK。安装器不重启服务、不修改现有 Nginx、Registry、应用或旧 sudoers。PROD 的 root Docker 必须已有私有 Registry 登录；新节点需要管理员一次性执行 `docker login registry.zane4j.com -u jenkins`。生产 helper 固定路径、严格校验输入、不接受任意 Compose/命令或挂载；helper 内容升级需由管理员审核后重新安装（不是每项目操作）。仅允许可信 Jenkins 任务访问 PROD Agent。Docker 权限近似 root，不能将任意 Docker CLI 权限授予不可信用户。

## 2. 环境配置在 Jenkins 页面管理

管理 Jenkins → Managed files（Config File Provider）→ Add a new Config → Custom file。ID 按 `项目名-dev`、`项目名-prod` 命名（无 .json 后缀）。下面四个文件内容可直接复制：

- [jenkins-springboot-demo-dev](configs/jenkins-springboot-demo-dev.json)
- [jenkins-springboot-demo-prod](configs/jenkins-springboot-demo-prod.json)
- [zane4j-website-dev](configs/zane4j-website-dev.json)
- [zane4j-website-prod](configs/zane4j-website-prod.json)

已有 springboot-dev/prod 不需要删除；新流水线按新 ID 读取 JSON。环境选择自动决定配置文件，无需另外填 ENV_CONFIG。配置字段：app 为项目名，environment 为 DEV/PROD，host_port 为主机端口（18000–18999，必须唯一），container_port 为 Docker 内端口，memory_mb 为 64–1024，health_probe 为镜像内已有的 wget/curl/bash，health_paths 为 1–4 个 HTTP 路径，env 为非敏感字符串。容器端口只绑定 127.0.0.1，restart always，并设置日志轮转与内存限制。不要将密码或 Token 写入 Managed Files。

## 3. Jenkins 任务模板（先创建测试任务）

新建 Pipeline `zane4j-website-universal`，或复制现有 zane4j-website 任务。将流水线定义设置为 Pipeline script from SCM → Git：

- Repository URL: https://github.com/zane4j/jenkins-springboot-demo.git
- Credentials: github-credentials（公开模板也可不配置，实际应用仓库仍需有相应读取权限）
- Branch Specifier: */main
- Script Path: ci-platform/Jenkinsfile

这是中央模板仓库，不是应用的源代码仓库。应用源码由 APP_NAME、CODE_BRANCH 决定。任何新项目都可复用同一模板，源码仓库固定为 https://github.com/zane4j/APP_NAME.git，Registry 固定为 registry.zane4j.com/APP_NAME。

在「配置」→「此项目是参数化的」设置：

| 参数 | 类型 | 配置 |
| --- | --- | --- |
| APP_NAME | Choice | zane4j-website（只放本任务项目名） |
| ACTION | Choice | BUILD_ONLY、DEPLOY_ONLY、BUILD_AND_DEPLOY（各一行） |
| CODE_BRANCH | String | 默认 main；也可尝试 Git Parameter，Use repository 指向实际项目，先构建一次后再确认能否正确显示分支，避免误列中央模板仓库分支 |
| TARGET_ENV | Choice | DEV、PROD |
| TARGET_NODES | Active Choices Reactive Parameter | Check Boxes；Referenced parameters: ACTION,TARGET_ENV |
| IMAGE_TAG | Image Tag Parameter | Registry URL https://registry.zane4j.com，镜像 zane4j-website，凭据 private-registry；如果新项目尚无镜像先构建，不需选版本 |
| PUBLISH_JUNIT | Boolean Parameter | website 不勾选；Spring Boot demo 勾选时需要 Dockerfile artifacts target 和 target/surefire-reports/*.xml |

TARGET_NODES 使用现有已验证的节点查询脚本，参考参数改为 ACTION,TARGET_ENV。也可在已有脚本中增加 BUILD_ONLY 时返回空值；若插件需要脚本签名审批，只审批管理员已审阅的代码。选择真实节点名（例如 built-in、mac 或 zane4j），而不是标签表达式。流水线会再次核对节点名称和 deploy/dev 或 deploy/prod 标签。

设置「丢弃旧的构建」保留 30 次。已有 private-registry 用户名密码凭据无需改动。参数来源于 UI，不在 Jenkinsfile 内重新声明。不同 ACTION 不需要的参数会被忽略；普通 Jenkins 参数表单可能仍显示这些字段，不承诺自动隐藏。

## 4. 验证和迁移

1. BUILD_ONLY，输入 main，生成时间戳镜像（北京时间 yyyyMMdd-HHmmss）并推送 Registry；不运行任何部署节点。Jenkins 只归档版本/commit 元数据，可选 JUnit 报告。
2. DEPLOY_ONLY，选刚刚发布或已经存在的版本、DEV、实际 Mac 节点。检查健康与容器；website 的本地服务端口为 18082，demo 为 18081。
3. 同一个镜像选择 PROD、zane4j，先确认一步初始化检查通过。website 示例服务只在服务器 127.0.0.1:18082 开放；执行 `curl -fsS http://127.0.0.1:18082/index.html`。不自动改现有网站域名/Nginx。
4. 验证后再把已有项目的任务改到中央 SCM 模板，或保留新任务并停用旧任务。现有 demo PROD 使用已安装且验证过的 deploy-jenkins-demo-v2 兼容入口；其原来 384 MiB、端口、环境配置保持不变。不要同时运行旧、新发布任务。

通用发布先拉取镜像，再更新 Compose，健康失败回滚前一个本地镜像和配置；首次失败则清理新容器。每个节点串行执行，失败则停止后续节点，不全局回滚已成功的其他节点。若端口冲突或现有容器与期望配置不一致，会失败，避免覆盖无关服务。已有容器仅支持符合限制的 stateless 单服务迁移；复杂 Compose、持久卷、数据库、特殊权限和动态域名需另行设计。

## 5. 后续新项目

应用仓库提供可正常构建的 Dockerfile（最终默认 stage 为运行镜像），镜像内提供所选 HTTP 检查工具。复制已验证的模板任务，修改 APP_NAME、IMAGE_TAG 镜像名，按需配置分支和 JUnit；在 Managed Files 页面新建 dev/prod 配置。提交构建、发布任务即可。无需 SSH 登录已初始化的服务器，不生成项目专属 sudoers/deploy.sh。现有 Registry 每项目保留 5 个版本的维护任务保持不变；若希望回滚到早于保留窗口的版本，需要额外保留策略。

## 本地离线测试

```bash
cd ci-platform
python3 -m unittest -v test_deploy
bash -n install-agent.sh
```

测试覆盖配置、首次发布失败清理、更新、回滚、拒绝错误迁移；实际 Jenkins、Docker 和远端初始化仍需按上述步骤验证。
