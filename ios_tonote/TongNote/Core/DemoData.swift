import Foundation

@MainActor
enum DemoData {
    static func seedIfNeeded() {
        let notes = NoteStore.shared
        let todos = TodoStore.shared
        guard notes.contentNotes.isEmpty, todos.todos.filter({ !$0.purged }).isEmpty else {
            return
        }

        let now = Date()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let twoDaysLater = calendar.date(byAdding: .day, value: 2, to: today) ?? today

        let sampleNotes: [Note] = [
            Note(
                id: newUUID(),
                title: "长江材料 复盘",
                body: """
                <p>今日 <strong>#长江材料(001296)</strong> 走势回顾与明日预案。</p>
                <h2>盘面回顾</h2>
                <p>早盘低开，午后在 20.5 附近反复争夺，收盘 +0.39%，全天成交缩量，属缩量企稳。</p>
                <h2>持仓指标</h2>
                <table data-fullwidth="0"><tr><td><p>收盘价</p></td><td><p>持仓成本</p></td><td><p>浮盈亏</p></td></tr><tr><td><p>20.50</p></td><td><p>20.60</p></td><td><p>-0.49%</p></td></tr></table>
                <h2>关键观察</h2>
                <ul><li>量能：缩量回踩，抛压减弱，上方 20.8 套牢盘压制。</li><li>筹码：20.2–20.5 区间密集，下方支撑夯实。</li></ul>
                <blockquote>若放量站稳 20.8 看 21.2；失守 20.2 则减仓，止损 19.8。</blockquote>
                <p>本文仅为个人记录，不构成投资建议。</p>
                """,
                createdAt: ISO8601.string(from: now.addingTimeInterval(-3_600)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-300)),
                tags: ["A股复盘"],
                notebook: Notebooks.work,
                pinned: true,
                contentFormat: NoteContentFormat.richText
            ),
            Note(
                id: newUUID(),
                title: "第四季度工作 OKR 草稿",
                body: "<p>Q4 核心目标：完成量化系统 V4.03 的实盘验证，跑通盘前报告自动化，并补齐移动端同步链路。</p><ul><li>目标一：核心流程自动化率提升到 90%</li><li>目标二：三端数据格式保持一致</li></ul>",
                createdAt: ISO8601.string(from: now.addingTimeInterval(-86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-86_400)),
                tags: ["待办"],
                notebook: Notebooks.work,
                contentFormat: NoteContentFormat.richText
            ),
            Note(
                id: newUUID(),
                title: "《非对称风险》读书笔记",
                body: "<p>「风险共担」一章：不要听那些不承担后果的人的建议。决策者必须把自己放进结果之中。</p><blockquote>真正的知识来自承担风险后的反馈。</blockquote>",
                createdAt: ISO8601.string(from: now.addingTimeInterval(-3 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-2 * 86_400)),
                tags: ["读书"],
                notebook: Notebooks.reading,
                contentFormat: NoteContentFormat.richText
            ),
            Note(
                id: newUUID(),
                title: "产品经理周会纪要",
                body: "<ol><li>登录链路改为网盘 OAuth；</li><li>同步改为增量；</li><li>移动端下周评审。</li></ol><p>行动项：补齐离线编辑和冲突副本的验收用例。</p>",
                createdAt: ISO8601.string(from: now.addingTimeInterval(-4 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-3 * 86_400)),
                tags: ["会议纪要"],
                notebook: Notebooks.work,
                contentFormat: NoteContentFormat.richText
            ),
            Note(
                id: newUUID(),
                title: "筹码峰用法整理",
                body: "<p>单峰密集 + 量价齐升是最稳的启动形态；双峰则看上方套牢盘压力。</p><h3>观察清单</h3><ul><li>筹码集中度</li><li>换手率变化</li><li>关键价位量能</li></ul>",
                createdAt: ISO8601.string(from: now.addingTimeInterval(-5 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-4 * 86_400)),
                tags: ["A股复盘"],
                notebook: Notebooks.invest,
                contentFormat: NoteContentFormat.richText
            )
        ]
        sampleNotes.forEach { notes.upsert($0) }

        let sampleTodos: [Todo] = [
            Todo(
                id: newUUID(),
                title: "整理 A 股复盘模板",
                notes: "<p>补齐盘面、指标与明日预案三个部分。</p>",
                status: TodoStatus.todo,
                plannedAt: ISO8601.startOfDayString(for: yesterday),
                createdAt: ISO8601.string(from: now.addingTimeInterval(-2 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-600))
            ),
            Todo(
                id: newUUID(),
                title: "补齐量化系统 V4.03 文档",
                notes: "<p>补充同步策略和异常恢复说明。</p>",
                status: TodoStatus.todo,
                plannedAt: ISO8601.startOfDayString(for: twoDaysLater),
                createdAt: ISO8601.string(from: now.addingTimeInterval(-3 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-3_600))
            ),
            Todo(
                id: newUUID(),
                title: "约谈打印机供应商",
                status: TodoStatus.todo,
                createdAt: ISO8601.string(from: now.addingTimeInterval(-86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-86_400))
            ),
            Todo(
                id: newUUID(),
                title: "移动端 UI 设计评审",
                notes: "<p>重点检查编辑器工具栏与任务详情。</p>",
                status: TodoStatus.doing,
                plannedAt: ISO8601.startOfDayString(for: today),
                startedAt: ISO8601.string(from: now.addingTimeInterval(-1_800)),
                createdAt: ISO8601.string(from: now.addingTimeInterval(-86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-1_800))
            ),
            Todo(
                id: newUUID(),
                title: "跑通盘前报告自动化",
                status: TodoStatus.done,
                completedAt: ISO8601.string(from: now.addingTimeInterval(-20 * 3_600)),
                createdAt: ISO8601.string(from: now.addingTimeInterval(-4 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-20 * 3_600))
            ),
            Todo(
                id: newUUID(),
                title: "旧版订阅入口下线",
                status: TodoStatus.terminated,
                createdAt: ISO8601.string(from: now.addingTimeInterval(-6 * 86_400)),
                updatedAt: ISO8601.string(from: now.addingTimeInterval(-5 * 86_400))
            )
        ]
        sampleTodos.forEach { todos.upsert($0) }
    }
}
