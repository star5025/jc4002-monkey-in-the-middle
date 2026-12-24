# JC4002 大作业 · 目录索引

> 最后整理：2026-12-24（报告已按第 33–37 轮改动更新并重新打包；正式页已迁移为验收版 UI；`monkey/` 为 v2.0 规则层）。原始文件仍在 `~/Downloads/`，未删除。

## 一、作业材料（根目录）

| 文件 | 说明 |
|---|---|
| `JC4002 Group Assessment 2026-27.pdf` | 题目原文：任务、评分（100 分）、提交清单、报告格式 |
| `JC4002-大作业选题库-2026-12-02.md` | **选题库（现行版）**：每个方案含背景、规则、示例回合，可直接发组员 |
| `JC4002-游戏设计素材库-2026-12-02.md` | 素材库（旧底稿）：方案对比表 + 可拆装机制，被上一份取代但保留 |
| `JC4002_InClassTest_Answers.docx` | 随堂测试答案，与本作业无关 |
| `InClassReport.pptx` | Group 12 课堂汇报（17 页，2026-12-09） |

## 二、游戏项目：`monkey/`（v2.0，2026-12-18）

```
monkey/
├── README.md                 规则、物品、运行方式、已知限制（英文，可直接改写进报告）
├── game.pl                   主程序：规则层 + 三类规划角色（持球者/猴/无球支援）
├── web.pl                    浏览器外壳：一个请求 = 一次 play_turn/1
├── pyperplan_runner.pl       从 Prolog 调 pyperplan 的桥
├── transcript.txt            一局完整的**赢局**（seed=8，已按 v2.0 重新生成）
├── report.pdf                课程报告（7 页，正文 2,990 词；源码在 report_build/）
├── pddl/
│   ├── holder-domain.pddl    持球者的域：move + pass
│   ├── chaser-domain.pddl    猴/无球支援的域：move（边由 problem 决定 8 向或 4 向）
│   ├── problem.pddl          开局默认版（每次调规划器前由 Prolog 重写）
│   └── problem.pddl.soln     规划器输出（生成物，可删）
├── webui/index.html          浏览器界面（双主题、header 控制、指令/交互模式、可拖动分栏、10 步导览）
├── webui/demo.html           验收 demo 留档（已并入 index.html，不再通过 HTTP 提供）
├── demo/                     对局回放（frames.js 已按 v2.0 规则重录）
└── JC4002-汇报准备-2026-12-09.md   10 分钟汇报稿
```

**运行**

```prolog
?- [game].  start.        % 终端版（命令可不带句号）
?- [web].   start_web.    % 浏览器版，http://127.0.0.1:8777/
```

**规划器路径**按以下顺序查找：环境变量 `PYPERPLAN_EXE` → `~/.jc4002-venv/bin/pyperplan` → 作者机器的 Windows 路径 → PATH 上的 `pyperplan`。找不到时会打印 `[planner unavailable ...]` 警告并走贪心兜底（不再静默）。

**演示种子**：赢 `?demo=win&seed=8`，规则综合演示输局 `?demo=full&seed=12`（URL 方式会写 `transcript.txt`；页面 header 的 Demo 菜单按钮不会）。

## 三、`archive/`

`archive/monkey-v0.3-2026-12-04/` 是上一版代码，附带三份分析文档（设计说明、评分对照表、现状审查）；`archive/monkey-v1.9-2026-12-08/` 是 v2.0 优化前的留底。**均已被 v2.0 取代，仅作留底**。

## 四、交付物（2026-12-18 完成）

- **`report.pdf`**：7 页，正文 **2,990 词**（文末附字数统计；无摘要、两端对齐、编号章节、2 图 3 表、ACM 参考文献）。根目录、`monkey/`、`report_build/` 各有一份；LaTeX 源码在 `report_build/report.tex`（`count_words.py` 复算字数，`webui.png` 为图 1）。2026-12-24 已按第 33–37 轮改动更新：五种道具（新增 magnet/spring）、靴子直线规则、交互模式与新版界面截图、PYTHONHASHSEED 复现、1000 局公平性数据。
- **`JC4002-CS-Group-12.zip`**（根目录，约 366 KB）：解压后为 `JC4002-CS-Group-12/`，内含 `monkey.pl`、`pyperplan_runner.pl`、`holder-domain.pddl`、`chaser-domain.pddl`、`problem.pddl`（开局默认版）、`transcript.txt`、`report.pdf`、`web.pl`、`webui/index.html`。打包暂存目录为 `submission/JC4002-CS-Group-12/`。2026-12-19 已同步正式版 UI、`step_hook/1` 与 `steps` 分步状态；2026-12-24 已换入更新后的 `report.pdf` 并重新打包。
- 压缩包内 `monkey.pl` = 项目 `game.pl`（仅改了文件头注释），`web.pl` 的 consult 已改为 `monkey.pl`；已解压到干净目录实测 `?- [monkey]. ?- start.`、`consult('web.pl')`、`init, selftest(4)` 均正常，规划器自动找到 `~/.jc4002-venv/bin/pyperplan`。

## 五、TODO（来自课堂汇报 PPT 的 Future work）

> 来源：`InClassReport.pptx` 第 16 页（Part 5，2026-12-09，基于 v1.9 汇报）。截至 2026-12-18（v2.0）四条均未实现。

**Main optimization goals（主要优化目标）**

- [ ] Add more usable items to the game to enhance game's playability.（增加更多可用道具，提升游戏可玩性）
- [ ] After adding the usable items, make minor adjustments to the basic rules to ensure the fairness and rationality of the game.（加入新道具后，对基础规则做小幅调整，保证公平性与合理性）

**Further optimization plan（进一步优化计划）**

- [ ] Optimize operation input: Control the character's movement and the use of items using the arrow keys and other methods, rather than by typing commands.（优化操作输入：用方向键等方式控制角色移动和道具使用，而不是靠输入命令）
- [ ] Provide more options for AI difficulty levels.（提供更多 AI 难度选项）

## 六、Git 仓库与回退（2026-12-19）

- 独立仓库：`https://github.com/star5025/jc4002-monkey-in-the-middle`（公开）。
- 迁移前基线：标签 `pre-ui-merge`；正式 UI 迁移在分支 `feat/ui-formal` 上按改动拆分提交（正式页迁移、移除 `/demo` 路由、同步提交包与 ZIP、文档更新），随后合并回 `main` 并打标签 `ui-formal-2026-12-19`。
- 回退单个改动用 `git revert <commit>`；整体回到迁移前用 `git checkout pre-ui-merge`（或 `git revert -m 1 ui-formal-2026-12-19`）。
- 细节见 `UI优化Demo说明-2026-12-18.md` 第 7 节。

## 七、公平性验证（1000 局，2026-12-24）

- 目录 `fairness/`：`fairness_1000.pl`（驱动脚本）、`results_1000.tsv`（1000 局逐局原始数据）、`fairness_report.md`（中文报告：方法、表格、卡方检验、结论、局限）。
- 方法：规则层模拟器，三个座位共用同一策略 `pol/1`、不调用规划器；开局猴子在 you/h1/h2 中均匀随机，初始位置与持球者随机；固定种子 `20261224`，重跑逐字节一致。
- 结果：you 319 / h1 319 / h2 349 胜，13 局 100 回合上限无胜者；已决 987 局三座位胜率 32.3% / 32.3% / 35.4%（χ²=1.82，df=2，p≈0.40）；开局猴子胜率 34.3%（期望 33.3%，χ²=0.46，p≈0.50）；玩家开局猴 33.7% vs 开局人 31.0%（χ²=1.53，p≈0.22）；人类/猴子得分 56.4% / 43.6%（每座位场均 5.08 vs 7.84）；平均 40.0 回合、场均 18.0 分。
- 复现：`swipl -q -s fairness/fairness_1000.pl -g "run_fairness(1000, 20261224, 'fairness/results_1000.tsv'), halt."`（项目根目录）；同种子下 `simstat(1000)` / `rolebal(1000)` / `baseline(1000)` 与 TSV 汇总一致。
