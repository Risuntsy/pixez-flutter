# Fork 维护与 Fedora RPM 发布

本 fork 在上游 [Notsfsssf/pixez-flutter](https://github.com/Notsfsssf/pixez-flutter) 之上维护 Linux 修复与 Fedora RPM 打包，补丁不回提上游。默认分支始终等于“上游 + fork 补丁”，同步上游和发布 RPM 是两条独立流程。

## 同步上游

[sync_upstream.yml](../../.github/workflows/sync_upstream.yml) 每 6 小时检查上游最新 Release，也可手动触发并指定 tag。默认分支已包含该 tag 的提交，或 `sync/upstream-<tag>` 分支已存在时直接跳过；否则把上游 tag 的提交推到 `sync/upstream-<tag>` 并向默认分支开 PR。

1. 无冲突时检查 diff 后用 Create a merge commit 合并。不要用 Squash 或 Rebase，否则上游历史丢失，下次同步会把同一批提交重新带进来。
2. 有冲突时在本地执行 `git fetch origin && git switch master && git merge origin/sync/upstream-<tag>`，解决冲突后推送 master，PR 会自动标记为已合并。
3. 不想同步某个版本时关闭 PR 并保留分支，workflow 不会再为该 tag 开 PR；删除分支后会在下次运行时重新开。

该 workflow 需要 `SYNC_TOKEN` secret：fine-grained PAT，仓库范围仅限本 fork，权限为 Contents、Pull requests、Workflows 读写。原因是 `GITHUB_TOKEN` 无法推送修改了 `.github/workflows` 的上游提交，且仓库默认不允许 Actions 创建 PR。未配置时回退到 `GITHUB_TOKEN`，此时需在仓库 Settings > Actions > General 勾选 Allow GitHub Actions to create and approve pull requests，并且上游改动 workflow 的版本仍会推送失败。

## 发布 Fedora RPM

[build_fedora.yml](../../.github/workflows/build_fedora.yml) 由形如 `<上游版本>-<fork 修订号>` 的 tag 触发，例如 `0.9.114-1`，构建的就是该 tag 指向的提交。tag 中的上游版本必须等于 `lib/constants.dart` 的 `tagName`，修订号对应 RPM 的 Release 字段，产物为 `pixez-0.9.114-1.fc45.x86_64.rpm`。

1. 合并上游新版本后从 `-1` 开始：`git tag 0.9.115-1 && git push origin 0.9.115-1`。
2. 同一上游版本下补丁有更新时递增修订号，例如 `0.9.115-2`。
3. 需要换 Fedora 版本或重建时，在 Actions 页面手动运行该 workflow，Use workflow from 选择对应 tag，并填写 `fedora_version`；已存在的 Release 会覆盖上传产物。

签名需要 `RPM_GPG_PRIVATE_KEY` 与 `RPM_GPG_PASSPHRASE` secret，密钥可用 [generate_gpg_key.sh](generate_gpg_key.sh) 生成。本地构建使用 [build_fedora_local.sh](build_fedora_local.sh)。
