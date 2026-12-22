# 七国杀云端强度总榜

本目录只提供程序、评测技能和操作说明。沿用云端已有的七国杀对战引擎、赛程包和云端对局库。无需读取本地历史战报、逐局分数、存档或客户端。停止中的其他试验不参与。

## 如何算分

* 原型池独立使用界标 25 将和风火林山 32 将。固定池每次仅让一名自制武将与原型将对战，按同一条原型基准计分。每人插入原型榜的位置为 1 加分数严格高于他的原型人数，与自制角色按固定分排序的名次分别展示。
* 互打池仅使用自制将。★ 标记自制将。互打名次和浮动分使用互打结果，浮动基准会随环境变化，不能替代固定分。
* 每对单挑三局，双方各有一次先手，第三局按原赛程轮换。五批合计目标为每将每身份五人 250 局、八人 200 局。按预先指定的计分席位统计，其余角色照常参战。三种模式都要求覆盖同池对手。只计正常决胜，异常和未决单列。
* 原始值 = 胜负 × 80% + 末段存活 × 10% + 实战贡献 × 10%。胜负和贡献的单挑、五人、八人权重为 10%、50%、40%。主公、忠臣、反贼、内奸在五人为 27%、23%、20%、30%，八人为 30%、23%、15%、32%。
* 末段只统计多人非主公，模式按 5 比 4 合并。存活至终局或最后三个角色回合内阵亡得 1，落败内奸进末段得 0.5，其余早退得 0。
* 贡献将伤害、治疗、有效击杀加总，乘以人数再除以人数与全局角色回合数中的较大值。对照原型池同模式同身份的逐局表现计算百分位，单挑按先后手分组，同值取中间位置。同阵营击杀、自杀不奖励，内奸击杀主公仅获胜时计入。历史数据不能区分友伤和对敌治疗，也未单列闪避和控制。
* 分别取各模式胜率、末段存活和实战贡献的池内中位数，再按上述权重合成基准。得分 = 60 × 原始值 ÷ 基准。固定分取独立 57 将基准，浮动分取自制互打基准。按未取整结果排序。报告含 2,000 次重抽样的 95% 区间。precision.json 只列出可能需要加测的对象。

## 云端接续

使用 Python 3.10+、NumPy 和已部署的 worker 运行环境。用普通 Python 启动，禁止 -O。以下路径相对于命令工作目录，按云端实际目录替换。plans 指含原始 index.json 和五份 plan-b*.jsonl.gz 的目录。分批目录使用解包后的输入，数据库使用各批最终有效修订，尤其前两批使用修订后的结果。

```sh
python -B rebuild_base.py --plans plans --engine base --db rebuild/rebuild.db --workers 4
```

这条命令仅供补齐旧赛程中云端缺少的 32,180 局。已有任务沿用原命令、数据库和引擎续跑，不重复启动。示例 cloud.before.json 如下。

```json
{
  "plans":"plans",
  "base":{"db":"base/results/matches.db","missing":[94333]},
  "rebuild_db":"rebuild/rebuild.db",
  "updates":[
    {"kind":"append","id":"delta-20261221-01","input":"d37/inbox","db":"d37/results/matches.db"},
    {"kind":"append","id":"delta-20261221-02","input":"d38/inbox","db":"d38/results/matches.db"},
    {"kind":"append","id":"delta-20261222-03-r2","input":"d39/inbox","db":"d39/results/matches.db"},
    {"kind":"append","id":"delta-20261222-04","input":"d40/inbox","db":"d40/results/matches.db"},
    {"kind":"replace","id":"delta-20261223-lyney","input":"lyney","heroes":["genshin/林尼"],"db":"lyney/results/matches.db"}
  ]
}
```

missing 只填写实际已隔离且没有入库的编号。若基库已补完 94333 则去掉该项。补跑库独立使用顶层 isolated_rebuild 指明最终隔离编号，不可把未跑完的部分列入。也可以在 base 或增量对象中用 catalog 替代 db，顶层 root 指向含索引所列分片的仓库，config 指向匹配该批的配置。增量 append 需要 schedule.jsonl 和 seat-swaps.jsonl，先加入新赛程，再移走被替代的旧计分席。replace 需要 schedule.jsonl 和 original-indices.jsonl，按原始编号整局替换，包含同桌其他人的计分席，不增加样本。新版替换放在旧版后面。

## 菲林斯与伊安珊

1. 将已部署的 40 将林尼版 worker 复制到独立目录 worker-new，保留配置、资源、hashes.json、各版 live 池及最新 lyney.lua，不带旧结果库。用本目录 heroes/flins.lua、heroes/iansan.lua 替换副本根目录同名文件。避免再运行会恢复旧技能的安装命令。
2. 菲林斯在出牌阶段限一次主动置灯，准备阶段收回仍在的灯并补摸一张，夜巡仍使用可闪的雷杀。伊安珊结束阶段点名必须弃一张手牌，另选是否令学员少摸一张，无手牌不能点名。其余技能沿用原规则。
3. 用同一批次目录生成并续跑。准备赛程无需等待旧任务结束。此轮合计 8,231 局，含 283 局双将同桌。与林尼批次重叠的 575 局同时使用三人的最新规则。同一原编号只处理一次，保留原座位、身份、种子、计分席和历史池大小。

```sh
python -B replay_heroes.py cloud.before.json --engine worker-new --work revision --prepare
python -B replay_heroes.py cloud.before.json --engine worker-new --work revision --workers 4
```

在 cloud.before.json 的 updates 末尾追加以下对象，另存为 cloud.final.json。

```json
{"kind":"replace","id":"revision-20261223-iansan-flins","input":"revision","db":"revision/matches.db","heroes":["genshin/伊安珊","genshin/菲林斯"]}
```

## 发布到云端固定目录

所有批次结束后运行下方命令。--out 指向专用榜单目录，每次成功会整体替换该目录，不要把源码、配置、对局库或其他文件放入其中。失败时保留前一期。可在配置顶层用 previous 指向上一期 results.json，用 reference_lock 指向另存的已确认原型 reference.json，防止固定基准漂移。仅检查输入可加 --check-input。

```sh
python -B ranking.py cloud.final.json --out 七国杀强度总榜
```

入口固定为 七国杀强度总榜/强度榜.md。保留分榜、分身份明细、逐将页面、计分拆解、未决局和独立验算文件在云端。后续技能变更继续按原始编号替换受影响局，保留未涉及的已有对局。无需上传本地计分底表或传回全部战报。
