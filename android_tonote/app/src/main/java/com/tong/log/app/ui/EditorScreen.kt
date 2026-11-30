package com.tong.log.app.ui

import android.annotation.SuppressLint
import android.webkit.WebView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Code
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.FormatBold
import androidx.compose.material.icons.filled.FormatColorFill
import androidx.compose.material.icons.filled.FormatColorText
import androidx.compose.material.icons.filled.FormatItalic
import androidx.compose.material.icons.filled.FormatListBulleted
import androidx.compose.material.icons.filled.FormatListNumbered
import androidx.compose.material.icons.filled.FormatQuote
import androidx.compose.material.icons.filled.StrikethroughS
import androidx.compose.material.icons.filled.FormatUnderlined
import androidx.compose.material.icons.filled.Image
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.Save
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.TableChart
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import com.tong.log.app.data.codec.MarkdownConverter
import com.tong.log.app.data.codec.RichTextTableCodec
import com.tong.log.app.data.model.Note
import com.tong.log.app.data.model.NoteContentFormat
import com.tong.log.app.data.store.AppStorage
import com.tong.log.app.data.store.AttachmentStore
import com.tong.log.app.data.store.NoteStore
import com.tong.log.app.data.sync.SyncCursorStore
import com.tong.log.app.data.sync.SyncEngine
import com.tong.log.app.data.sync.SyncScope
import com.tong.log.app.data.model.QUICK_SYNC_NOTE_ID
import androidx.activity.compose.BackHandler
import com.tong.log.app.ui.theme.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.json.JSONObject

private val BASE_URL get() = "file://${AppStorage.rootDir.absolutePath}/"

/** 富文本编辑器：WebView + contenteditable，正文即受控 HTML，与 Mac 端格式互通。 */
@OptIn(ExperimentalLayoutApi::class)
@SuppressLint("SetJavaScriptEnabled", "JavascriptInterface")
@Composable
fun EditorScreen(noteId: String, onBack: () -> Unit) {
    val context = androidx.compose.ui.platform.LocalContext.current
    // 订阅笔记列表而不是一次性读 NoteStore.note()：加标签等改动才会立刻反映到顶部标签行
    val allNotes by NoteStore.notes.collectAsState()
    val note = allNotes.firstOrNull { it.id.equals(noteId, ignoreCase = true) }
    if (note == null) {
        LaunchedEffect(Unit) { onBack() }
        return
    }
    // Markdown 笔记手机端只读：正文不可编辑、不显示格式工具栏，避免「能改却存不上」
    val readOnly = note.contentFormat != NoteContentFormat.RICH_TEXT
    var title by remember { mutableStateOf(note.title) }
    var showColorMenu by remember { mutableStateOf(false) }
    var showHighlightMenu by remember { mutableStateOf(false) }
    var showLinkDialog by remember { mutableStateOf(false) }
    var showTableDialog by remember { mutableStateOf(false) }
    var showMore by remember { mutableStateOf(false) }
    var showTitleDialog by remember { mutableStateOf(false) }
    var showTagDialog by remember { mutableStateOf(false) }
    var webView by remember { mutableStateOf<WebView?>(null) }
    val scope = rememberCoroutineScope()

    // 右上角文字动作按钮的切换信号：
    // ① edited —— WebView 正文被用户输入改动（JS bridge 通知，原生侧不落盘，点「保存」时才写）；
    // ② noteDirty —— 本篇已有未同步变更（上次编辑遗留 / 工具栏操作触发 captureBody 标脏）。
    // dirtyCount 只作重组触发，本篇是否脏按 noteId 精确判断，避免别的笔记改动影响这里。
    val dirtyCount by SyncCursorStore.dirtyCount.collectAsState()
    var edited by remember { mutableStateOf(false) }
    val noteDirty = dirtyCount >= 0 && SyncCursorStore.cursor(noteId, false)?.dirty == true
    val needSave = edited || noteDirty

    // 键盘开合会把 WebView 压小，Chromium 不会主动把光标滚进新的可视区，
    // 正文脚本里的 resize 兜底偶发不触发，所以再从原生侧按 IME 高度变化补两次校正。
    val imeBottom = WindowInsets.ime.asPaddingValues().calculateBottomPadding()
    LaunchedEffect(imeBottom) {
        val wv = webView ?: return@LaunchedEffect
        delay(180)
        wv.evaluateJavascript("window.__caretIntoView && window.__caretIntoView();", null)
        delay(220)
        wv.evaluateJavascript("window.__caretIntoView && window.__caretIntoView();", null)
    }

    /**
     * 取回 WebView 正文。命令与取 HTML 放进同一次 evaluateJavascript，
     * 避免 execCommand 还没落地就先存了旧 DOM（工具栏操作偶发不生效）。
     *
     * 旧 Markdown 笔记在 Android 只做有损 HTML 渲染，若把 innerHTML 写回，会把 Mac 的
     * Markdown 原稿永久改写并强制改成 richText —— 标脏同步接通后会真的写坏云端数据。
     * 因此这类笔记在手机端只阅读、不回写正文。
     */
    fun captureBody(command: String? = null) {
        if (note.contentFormat != NoteContentFormat.RICH_TEXT) return
        val wv = webView ?: return
        val script = if (command == null) "document.body.innerHTML"
        else "(function(){ $command return document.body.innerHTML; })()"
        wv.evaluateJavascript(script) { v ->
            val html = jsString(v).replace(BASE_URL, "")
            if (html.isBlank()) return@evaluateJavascript
            NoteStore.updateContent(noteId, html, NoteContentFormat.RICH_TEXT)
        }
    }

    fun saveBody() = captureBody()

    // 离开编辑器（返回键 / 左上角返回）：正文先落盘，再由引擎在自己的作用域里立刻上传
    fun leave() {
        if (edited) saveBody()
        SyncEngine.flushNotesSoon()
        onBack()
    }
    BackHandler { leave() }

    // 点开笔记：先拉远端（插队，优先于定时轮）；本篇没被用户改过且拉到新内容时，刷新编辑器
    LaunchedEffect(noteId) {
        val before = NoteStore.note(noteId)?.body
        SyncEngine.request(SyncScope.OneNote(noteId))
        // 若请求被排进队列，request 立即返回；等同步空闲后再看有没有拉到新内容
        var waited = 0
        while (SyncEngine.status.value.isSyncing && waited < 60) { delay(300); waited++ }
        val after = NoteStore.note(noteId) ?: return@LaunchedEffect
        if (after.body != before && !edited) {
            title = after.title
            val html = if (after.contentFormat == NoteContentFormat.RICH_TEXT) after.body
            else MarkdownConverter.toHtml(after.body)
            webView?.loadDataWithBaseURL(
                BASE_URL,
                buildEditorHtml(html, after.contentFormat == NoteContentFormat.RICH_TEXT),
                "text/html", "utf-8", null
            )
        }
    }

    // 编辑中定时自动保存并上传：「快同步」15 秒，其它笔记 30 秒
    LaunchedEffect(noteId) {
        val interval = if (noteId.equals(QUICK_SYNC_NOTE_ID, ignoreCase = true))
            SyncEngine.QUICK_NOTE_UPLOAD_INTERVAL_MS else SyncEngine.NOTES_UPLOAD_INTERVAL_MS
        while (true) {
            delay(interval)
            if (edited || SyncCursorStore.cursor(noteId, false)?.dirty == true) {
                if (edited) saveBody()
                delay(350)
                SyncEngine.flushNotes()
                edited = false
            }
        }
    }

    fun exec(cmd: String, value: String? = null) {
        val js = if (value == null) "document.execCommand('$cmd');"
        else "document.execCommand('$cmd', false, '$value');"
        captureBody(js)
    }

    /**
     * 列表按钮循环切换层级，与 Mac 的扁平 `<li data-level="n">` 结构对齐（缩进用 data-level，不嵌套 <ul>）：
     *   无序：正文 → 一级(•) → 二级(○) → 正文
     *   有序：正文 → 一级(1.) → 二级(a.) → 正文
     */
    fun execListCycle(tag: String) {
        if (note.contentFormat != NoteContentFormat.RICH_TEXT) return
        val wv = webView ?: return
        val tagUpper = tag.uppercase()
        val cmd = if (tag == "ol") "insertOrderedList" else "insertUnorderedList"
        // 无序 / 有序都是「正文 → 一级 → 二级 → 正文」两级循环
        val maxLevel = 1
        val js = """
            (function(){
              function findLi(n){
                while(n && n.nodeType !== 9){
                  if(n.nodeType === 1 && n.tagName === 'LI') return n;
                  n = n.parentNode;
                }
                return null;
              }
              var sel = window.getSelection();
              if(!sel || sel.rangeCount === 0) return document.body.innerHTML;
              var node = sel.anchorNode;
              if(node && node.nodeType === 3) node = node.parentNode;
              var li = findLi(node);
              if(!li){
                document.execCommand('$cmd');
              } else {
                var list = li.parentNode;
                var same = list && list.tagName === '$tagUpper';
                if(!same){
                  document.execCommand('$cmd');
                } else {
                  var level = parseInt(li.getAttribute('data-level') || '0', 10);
                  if(level < $maxLevel){
                    li.setAttribute('data-level', String(level + 1));
                  } else {
                    li.removeAttribute('data-level');
                    document.execCommand('$cmd');
                  }
                }
              }
              return document.body.innerHTML;
            })()
        """.trimIndent()
        wv.evaluateJavascript(js) { v ->
            val html = jsString(v).replace(BASE_URL, "")
            if (html.isBlank()) return@evaluateJavascript
            NoteStore.updateContent(noteId, html, NoteContentFormat.RICH_TEXT)
        }
    }

    /**
     * 引用 / 代码块按钮：toggle 切换。
     * - 光标不在对应块里 → formatBlock 包一层；
     * - 光标已在对应块里（含历史嵌套的多层）→ 逐层 unwrap 解回正文，
     *   避免重复点击无限嵌套（引用绿线越叠越多、代码块层层加框）。
     */
    fun execBlockToggle(tag: String) {
        if (note.contentFormat != NoteContentFormat.RICH_TEXT) return
        val wv = webView ?: return
        val target = tag.uppercase()
        val js = """
            (function(){
              var target = '$target';
              var sel = window.getSelection();
              if(!sel || sel.rangeCount === 0) return document.body.innerHTML;
              var node = sel.anchorNode;
              if(node && node.nodeType === 3) node = node.parentNode;
              // 从光标向上收集所有同类型祖先块（历史嵌套的层一次解干净）
              var blocks = [];
              while(node && node.nodeType !== 9){
                if(node.nodeType === 1 && node.tagName === target) blocks.push(node);
                node = node.parentNode;
              }
              if(blocks.length){
                blocks.forEach(function(b){
                  var p = b.parentNode;
                  if(!p) return;
                  while(b.firstChild) p.insertBefore(b.firstChild, b);
                  p.removeChild(b);
                });
              } else {
                document.execCommand('formatBlock', false, target.toLowerCase());
              }
              return document.body.innerHTML;
            })()
        """.trimIndent()
        wv.evaluateJavascript(js) { v ->
            val html = jsString(v).replace(BASE_URL, "")
            if (html.isBlank()) return@evaluateJavascript
            NoteStore.updateContent(noteId, html, NoteContentFormat.RICH_TEXT)
        }
    }

    val pickImage = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        uri?.let {
            val rel = AttachmentStore.importImage(it, noteId)
            if (rel == null) {
                android.widget.Toast.makeText(context, "图片导入失败，请换一张重试", android.widget.Toast.LENGTH_SHORT).show()
            } else {
                captureBody("document.execCommand('insertImage', false, '$rel');")
            }
        }
    }

    // 编辑器是二级页面，标题栏必须避开状态栏。
    // 底部取「导航栏 / 输入法」中较大者：Android 15（targetSdk 35）边到边后，
    // adjustResize 不再替应用缩小窗口，必须显式消费 IME inset，否则弹键盘会盖住正在编辑的正文。
    // 注意：IME inset 只有在 decorFitsSystemWindows=false 时才会下发到 Compose，
    // 所以 MainActivity 里必须调用 enableEdgeToEdge()（见 MainActivity.onCreate）。
    Column(
        Modifier
            .fillMaxSize()
            .background(Color.White)
            .windowInsetsPadding(WindowInsets.systemBars.only(WindowInsetsSides.Top))
            .windowInsetsPadding(WindowInsets.ime.union(WindowInsets.systemBars.only(WindowInsetsSides.Bottom)))
    ) {
        // 顶部导航：返回 + 笔记标题（单行省略，改标题走右上角菜单）
        Row(
            Modifier.fillMaxWidth().padding(start = 4.dp, end = 0.dp, top = 1.dp, bottom = 1.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = { leave() }) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回", tint = TextPrimary)
            }
            Text(
                text = title.ifBlank { "无标题" },
                modifier = Modifier.weight(1f).padding(horizontal = 4.dp),
                color = if (title.isBlank()) TextQuaternary else TextPrimary,
                fontSize = 17.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            // 右上角图标按钮（无底色，同步图标与「任务」页顶栏一致，同步中旋转）：
            // 「同步」= 用云端本篇覆盖本地（远程 → 本地），循环箭头图标；
            // 「保存」= 本地有变更后，先落盘再推云端（本地 → 本地 + 远程），保存图标。
            // 两者互斥显示，不会出现「有改动却提供同步覆盖」的危险入口。
            // saving：点保存到上传完成的整段时间（含落盘前的 350ms 等待），
            // 期间图标一律显示转圈箭头，不让保存图标转。
            var saving by remember { mutableStateOf(false) }
            val syncing = SyncEngine.status.collectAsState().value.isSyncing || saving
            val spin = rememberInfiniteTransition(label = "editor-sync-spin")
            val angle by spin.animateFloat(
                initialValue = 0f,
                targetValue = 360f,
                animationSpec = infiniteRepeatable(tween(900, easing = LinearEasing)),
                label = "editor-sync-angle"
            )
            IconButton(
                enabled = !syncing,
                onClick = {
                        if (needSave) {
                            // 保存：正文写回本地，再推到云端。captureBody 是异步回写，
                            // 等落盘完成后再 syncSingleNote，否则会把旧内容推上去。
                            saveBody()
                            saving = true
                            scope.launch {
                                try {
                                    delay(350)
                                    SyncEngine.syncSingleNote(noteId)
                                    edited = false
                                } finally {
                                    saving = false
                                }
                            }
                        } else {
                            // 同步：强制拉云端本篇覆盖本地，并刷新编辑器内容
                            scope.launch {
                                val remote = SyncEngine.pullSingleNote(noteId)
                                if (remote != null) {
                                    title = remote.title
                                    val html = if (remote.contentFormat == NoteContentFormat.RICH_TEXT) remote.body
                                    else MarkdownConverter.toHtml(remote.body)
                                    webView?.loadDataWithBaseURL(
                                        BASE_URL,
                                        buildEditorHtml(html, remote.contentFormat == NoteContentFormat.RICH_TEXT),
                                        "text/html", "utf-8", null
                                    )
                                    edited = false
                                }
                            }
                        }
                }
            ) {
                Icon(
                    imageVector = if (needSave && !syncing) Icons.Default.Save else Icons.Default.Refresh,
                    contentDescription = when {
                        syncing -> "同步中"
                        needSave -> "保存"
                        else -> "同步"
                    },
                    tint = when {
                        syncing -> Green
                        needSave -> Green
                        else -> TextPrimary
                    },
                    modifier = if (syncing) Modifier.rotate(angle) else Modifier
                )
            }
            // 更多按钮与同步图标留一点间距
            Box(
                Modifier
                    .size(38.dp)
                    .clip(RoundedCornerShape(19.dp))
                    .clickable { showMore = true },
                contentAlignment = Alignment.Center
            ) {
                Icon(Icons.Default.MoreVert, contentDescription = "更多", tint = TextPrimary, modifier = Modifier.size(20.dp))
            }
        }
        // 标题栏分割线
        TopBarDivider()
        Spacer(Modifier.height(4.dp))

        // 第一行：笔记本 + 标签（数量多时自动换行）
        FlowRow(
            Modifier.fillMaxWidth().padding(start = 16.dp, end = 16.dp, top = 0.dp, bottom = 6.dp),
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Text(
                note.notebook,
                Modifier.clip(RoundedCornerShape(6.dp)).background(GreenTint).padding(horizontal = 8.dp, vertical = 2.dp),
                color = GreenHover, fontSize = 11.sp
            )
            note.tags.forEach { tag ->
                // 与首页标签 chip 同一样式（蓝色系胶囊，未选中态）
                Text(
                    "# $tag",
                    Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(BaiduTint)
                        .padding(horizontal = 10.dp, vertical = 2.dp),
                    color = BaiduDeep,
                    fontSize = 11.sp,
                    maxLines = 1,
                    softWrap = false,
                    fontWeight = FontWeight.Medium
                )
            }
            Spacer(Modifier.width(8.dp))
            Text(
                if (note.contentFormat == NoteContentFormat.RICH_TEXT) "定时 / 返回自动同步"
                else "Markdown 笔记 · 只读",
                color = TextTertiary, fontSize = 10.sp
            )
        }

        if (readOnly) {
            Text(
                "此笔记为 Markdown 格式，手机端暂不支持编辑，请在电脑端修改",
                Modifier
                    .fillMaxWidth()
                    .background(BaiduTint)
                    .padding(horizontal = 16.dp, vertical = 6.dp),
                color = BaiduDeep,
                fontSize = 12.sp
            )
        }

        // 第二行：格式操作条（自底部上移，自动换行）。
        // 图标 chip 样式与 Mac 端 SelectionFormatBar 一致：浅灰圆角底、分隔线分组、
        // 顺序 = 段落样式 → 引用/代码/列表 → B/I/U/S → 颜色 → 链接/图片/表格
        if (!readOnly) FlowRow(
            Modifier
                .fillMaxWidth()
                .background(Color(0xFFFAFAFB))
                .padding(horizontal = 8.dp, vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(3.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            FmtTextChip("正文") { exec("formatBlock", "p") }
            FmtTextChip("H1") { exec("formatBlock", "h1") }
            FmtTextChip("H2") { exec("formatBlock", "h2") }
            FmtTextChip("H3") { exec("formatBlock", "h3") }
            FmtSep()
            FmtIconButton(Icons.Default.FormatQuote, "引用") { execBlockToggle("blockquote") }
            FmtIconButton(Icons.Default.Code, "代码块") { execBlockToggle("pre") }
            FmtIconButton(Icons.Default.FormatListBulleted, "无序列表") { execListCycle("ul") }
            FmtIconButton(Icons.Default.FormatListNumbered, "有序列表") { execListCycle("ol") }
            FmtSep()
            FmtIconButton(Icons.Default.FormatBold, "加粗") { exec("bold") }
            FmtIconButton(Icons.Default.FormatItalic, "斜体") { exec("italic") }
            FmtIconButton(Icons.Default.FormatUnderlined, "下划线") { exec("underline") }
            FmtIconButton(Icons.Default.StrikethroughS, "删除线") { exec("strikeThrough") }
            FmtSep()
            FmtIconButton(Icons.Default.FormatColorText, "文字颜色") { showColorMenu = true }
            FmtIconButton(Icons.Default.FormatColorFill, "背景颜色") { showHighlightMenu = true }
            FmtSep()
            FmtIconButton(Icons.Default.Link, "插入链接") { showLinkDialog = true }
            FmtIconButton(Icons.Default.Image, "插入图片") { pickImage.launch("image/*") }
            FmtIconButton(Icons.Default.TableChart, "插入表格") { showTableDialog = true }
        }
        if (!readOnly) HorizontalDivider(color = LineSoft)

        // WebView 编辑器
        AndroidView(
            modifier = Modifier.weight(1f),
            factory = { ctx ->
                WebView(ctx).apply {
                    settings.javaScriptEnabled = true
                    settings.domStorageEnabled = true
                    // 正文图片是相对路径 attachments/<noteId>/<uuid>.<ext>，靠 BASE_URL 解析成 file:// 子资源。
                    // Android 11+ allowFileAccess 默认 false；loadDataWithBaseURL 的 data: 页面
                    // 访问 file:// 子资源还需要 allowFileAccessFromFileURLs，缺一则图片全部加载失败
                    settings.allowFileAccess = true
                    settings.allowFileAccessFromFileURLs = true
                    // 正文输入 → 切「保存」。loadDataWithBaseURL 加载的是 data: 页面，
                    // addJavascriptInterface 注入的对象在部分机型上不可见，改用 console 通道最稳；
                    // 回调在 WebView 线程，post 回主线程再改 Compose state。
                    webChromeClient = object : android.webkit.WebChromeClient() {
                        override fun onConsoleMessage(msg: android.webkit.ConsoleMessage): Boolean {
                            if (msg.message() == "__TONOTE_EDITED__") {
                                this@apply.post { edited = true }
                                return true
                            }
                            return super.onConsoleMessage(msg)
                        }
                    }
                    webView = this
                    val initialHtml = if (note.contentFormat == NoteContentFormat.RICH_TEXT) note.body
                    else MarkdownConverter.toHtml(note.body)
                    loadDataWithBaseURL(
                        BASE_URL,
                        buildEditorHtml(initialHtml, note.contentFormat == NoteContentFormat.RICH_TEXT),
                        "text/html", "utf-8", null
                    )
                }
            }
        )
    }

    // 文字颜色
    if (showColorMenu) {
        OptionDialog("文字颜色", onDismiss = { showColorMenu = false }) {
            listOf("#1D1D1F", "#E5484D", "#F59E42", "#F7CE46", "#35A45A", "#2F7BEE", "#C86DD7", "#86868B", "#1A9E5C").forEach { c ->
                ColorItem(c) { exec("foreColor", c); showColorMenu = false }
            }
        }
    }

    // 背景高亮
    if (showHighlightMenu) {
        OptionDialog("背景颜色", onDismiss = { showHighlightMenu = false }) {
            listOf("#FCEFB4", "#DCEFD8", "#D6EFF0", "#D9E6F8", "#FBE4D6", "#F2F2F4", "#F7CE46", "#35A45A", "#FFFFFF").forEach { c ->
                ColorItem(c) { exec("hiliteColor", c); showHighlightMenu = false }
            }
        }
    }

    // 链接
    if (showLinkDialog) {
        var url by remember { mutableStateOf("https://") }
        EditorDialog(
            title = "插入链接",
            onDismiss = { showLinkDialog = false },
            confirmLabel = "确定",
            onConfirm = {
                exec("createLink", url)
                showLinkDialog = false
            }
        ) {
            OutlinedTextField(value = url, onValueChange = { url = it }, singleLine = true, modifier = Modifier.fillMaxWidth())
        }
    }

    // 表格
    if (showTableDialog) {
        var rows by remember { mutableStateOf(3) }
        var cols by remember { mutableStateOf(3) }
        EditorDialog(
            title = "插入表格",
            onDismiss = { showTableDialog = false },
            confirmLabel = "插入",
            onConfirm = {
                val html = RichTextTableCodec.makeTableHtml(rows, cols)
                exec("insertHTML", html)
                showTableDialog = false
            }
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                NumberStepper("行", rows) { rows = it }
                NumberStepper("列", cols) { cols = it }
            }
        }
    }

    // 编辑标题
    if (showTitleDialog) {
        var draft by remember(title) { mutableStateOf(title) }
        EditorDialog(
            title = "编辑标题",
            onDismiss = { showTitleDialog = false },
            confirmLabel = "保存",
            onConfirm = {
                val t = draft.trim()
                title = t
                NoteStore.updateTitle(noteId, t)
                showTitleDialog = false
            }
        ) {
            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it },
                singleLine = true,
                placeholder = { Text("笔记标题", fontSize = 14.sp) },
                modifier = Modifier.fillMaxWidth()
            )
        }
    }

    // 添加标签：规则与 Mac 一致（去首尾空白、不能空、本篇不重复）；下方列出其它笔记已用过的标签，点一下填入
    if (showTagDialog) {
        var draft by remember { mutableStateOf("") }
        var error by remember { mutableStateOf<String?>(null) }
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) { focus.requestFocus() }
        // 读最新的 note，避免对话框开着时标签变了还拿旧的比较
        val currentTags = NoteStore.note(noteId)?.tags ?: note.tags
        val suggestions = remember(allNotes, currentTags) { NoteStore.allTags.filter { it !in currentTags } }
        fun commit() {
            val t = draft.trim()
            when {
                t.isEmpty() -> error = "标签不能为空"
                t in currentTags -> error = "这篇笔记已有该标签"
                else -> {
                    NoteStore.addTag(noteId, t)
                    showTagDialog = false
                }
            }
        }
        EditorDialog(
            title = "添加标签",
            onDismiss = { showTagDialog = false },
            confirmLabel = "添加",
            onConfirm = { commit() }
        ) {
            OutlinedTextField(
                value = draft,
                onValueChange = { draft = it; error = null },
                singleLine = true,
                placeholder = { Text("标签名称", fontSize = 14.sp) },
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { commit() }),
                isError = error != null,
                modifier = Modifier.fillMaxWidth().focusRequester(focus)
            )
            if (error != null) {
                Text(error!!, color = Red, fontSize = 11.sp, modifier = Modifier.padding(top = 4.dp))
            }
            if (suggestions.isNotEmpty()) {
                Text("已有标签", color = TextTertiary, fontSize = 11.sp, modifier = Modifier.padding(top = 12.dp, bottom = 6.dp))
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.padding(bottom = 8.dp)
                ) {
                    suggestions.forEach { tag ->
                        Text(
                            "# $tag",
                            Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(BaiduTint)
                                .clickable { draft = tag; error = null }
                                .padding(horizontal = 10.dp, vertical = 4.dp),
                            color = BaiduDeep,
                            fontSize = 12.sp,
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }

    // 更多菜单
    if (showMore) {
        OptionDialog("更多操作", onDismiss = { showMore = false }) {
            OptionItem("编辑标题") {
                showMore = false
                showTitleDialog = true
            }
            OptionDivider()
            OptionItem("添加标签") {
                showMore = false
                showTagDialog = true
            }
            OptionDivider()
            OptionItem("同步本篇") {
                scope.launch { SyncEngine.syncSingleNote(noteId) }
                showMore = false
            }
            OptionDivider()
            OptionItem("删除笔记（移入回收站）", danger = true) {
                NoteStore.moveToTrash(noteId); showMore = false; onBack()
            }
        }
    }
}

/**
 * 行 / 列步进器：[-] 数字 [+]，默认 3，范围 1..10。
 * 两行独立摆放（行一行、列一行），比原来 1..6 的数字胶囊更省横向空间。
 */
@Composable
private fun NumberStepper(label: String, value: Int, onChange: (Int) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text(label, fontSize = 13.sp, color = TextSecondary, modifier = Modifier.width(28.dp))
        Spacer(Modifier.width(10.dp))
        Box(
            Modifier
                .size(30.dp)
                .clip(RoundedCornerShape(7.dp))
                .background(Color(0xFFF0F0F2))
                .clickable(enabled = value > 1) { onChange((value - 1).coerceAtLeast(1)) },
            contentAlignment = Alignment.Center
        ) {
            Text("−", fontSize = 16.sp, color = if (value > 1) TextPrimary else TextQuaternary)
        }
        Text(
            "$value",
            fontSize = 14.sp,
            fontWeight = FontWeight.SemiBold,
            color = TextPrimary,
            textAlign = TextAlign.Center,
            modifier = Modifier.width(52.dp)
        )
        Box(
            Modifier
                .size(30.dp)
                .clip(RoundedCornerShape(7.dp))
                .background(Color(0xFFF0F0F2))
                .clickable(enabled = value < 10) { onChange((value + 1).coerceAtMost(10)) },
            contentAlignment = Alignment.Center
        ) {
            Text("+", fontSize = 16.sp, color = if (value < 10) TextPrimary else TextQuaternary)
        }
    }
}

/** 图标 chip：样式对齐 Mac 端 SelectionFormatBar 的 actionIcon（浅灰圆角底 + 图标）。 */
@Composable
private fun FmtIconButton(icon: androidx.compose.ui.graphics.vector.ImageVector, desc: String, onClick: () -> Unit) {
    Box(
        Modifier
            .size(width = 30.dp, height = 26.dp)
            .clip(RoundedCornerShape(5.dp))
            .background(Color(0xFFF4F4F6))
            .clickable(onClick = onClick),
        contentAlignment = Alignment.Center
    ) {
        Icon(icon, contentDescription = desc, tint = TextSecondary, modifier = Modifier.size(16.dp))
    }
}

/** 文字 chip：对齐 Mac 端的 actionText（正文 / H1 / H2 / H3）。 */
@Composable
private fun FmtTextChip(label: String, onClick: () -> Unit) {
    Box(
        Modifier
            .height(26.dp)
            .clip(RoundedCornerShape(5.dp))
            .background(Color(0xFFF4F4F6))
            .clickable(onClick = onClick)
            .padding(horizontal = 7.dp),
        contentAlignment = Alignment.Center
    ) {
        Text(label, fontSize = 11.sp, fontWeight = FontWeight.Medium, color = TextSecondary)
    }
}

@Composable
private fun FmtSep() {
    Box(Modifier.width(1.dp).height(18.dp).padding(horizontal = 4.dp).background(Line))
}

/** 底部抽屉：从屏幕底部上滑、贴底全宽（下边留 6dp），用于「更多操作」等选项列表。 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun OptionDialog(title: String, onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        containerColor = Color.White,
        shape = RoundedCornerShape(topStart = 16.dp, topEnd = 16.dp),
        dragHandle = null,
        modifier = Modifier.padding(bottom = 6.dp)
    ) {
        Column(Modifier.navigationBarsPadding()) {
            Text(
                title,
                Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 15.dp),
                color = TextPrimary,
                fontSize = 16.sp,
                fontWeight = FontWeight.Bold
            )
            HorizontalDivider(thickness = 0.75.dp, color = LineHair)
            Column(content = content)
            Spacer(Modifier.height(10.dp))
            // 底部取消按钮：浅灰胶囊，左右边距与选项分割线一致（48dp），两者同宽
            Box(
                Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 48.dp)
                    .clip(RoundedCornerShape(24.dp))
                    .background(Color(0xFFF2F2F5))
                    .clickable(onClick = onDismiss)
                    .padding(vertical = 12.dp),
                contentAlignment = Alignment.Center
            ) {
                Text("取消", fontSize = 15.sp, fontWeight = FontWeight.Medium, color = TextPrimary)
            }
            Spacer(Modifier.height(10.dp))
        }
    }
}

/**
 * 统一样式的弹窗：标题加粗 + 标题下分割线 + 紧凑下边距；
 * 传 confirmLabel/onConfirm 时底部带「取消 / 确认」按钮行。
 * 不用 M3 AlertDialog，因为它的固定 padding 会把标题和底部撑得很空。
 */
@Composable
private fun EditorDialog(
    title: String,
    onDismiss: () -> Unit,
    confirmLabel: String? = null,
    onConfirm: (() -> Unit)? = null,
    content: @Composable ColumnScope.() -> Unit
) {
    Dialog(onDismissRequest = onDismiss) {
        Surface(
            shape = RoundedCornerShape(14.dp),
            color = Color.White,
            shadowElevation = 6.dp,
            modifier = Modifier.fillMaxWidth()
        ) {
            Column {
                Text(
                    title,
                    Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 11.dp),
                    color = TextPrimary,
                    fontSize = 14.sp,
                    fontWeight = FontWeight.Bold
                )
                HorizontalDivider(thickness = 0.75.dp, color = LineHair)
                Column(Modifier.padding(horizontal = 16.dp, vertical = 4.dp), content = content)
                if (confirmLabel != null && onConfirm != null) {
                    HorizontalDivider(thickness = 0.5.dp, color = LineHair)
                    Row(
                        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp),
                        horizontalArrangement = Arrangement.End,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        TextButton(onClick = onDismiss) { Text("取消", color = TextSecondary) }
                        TextButton(onClick = { onConfirm() }) {
                            Text(confirmLabel, color = GreenHover, fontWeight = FontWeight.SemiBold)
                        }
                    }
                }
            }
        }
    }
}

/** 选项之间的分割线（0.5dp 发丝线，左右留 48dp 边距）。 */
@Composable
private fun OptionDivider() {
    HorizontalDivider(thickness = 0.5.dp, color = LineHair, modifier = Modifier.padding(horizontal = 48.dp))
}

@Composable
private fun OptionItem(label: String, danger: Boolean = false, onClick: () -> Unit) {
    Text(
        label,
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 16.dp),
        color = if (danger) Red else TextPrimary,
        fontSize = 14.sp,
        textAlign = TextAlign.Center
    )
}

@Composable
private fun ColumnScope.ColorItem(hex: String, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(Modifier.size(26.dp).clip(RoundedCornerShape(7.dp)).background(Color(android.graphics.Color.parseColor(hex))))
        Spacer(Modifier.width(10.dp))
        Text(hex, fontSize = 13.sp, color = TextSecondary)
    }
}

private fun jsString(value: String?): String {
    if (value == null || value == "null") return ""
    return try {
        JSONObject("{\"v\":$value}").optString("v")
    } catch (e: Exception) {
        value.removeSurrounding("\"").replace("\\n", "\n").replace("\\\"", "\"").replace("\\\\", "\\")
    }
}

private fun buildEditorHtml(body: String, editable: Boolean = true): String {
    val css = """
        *{box-sizing:border-box}
        body{font-family:-apple-system,"PingFang SC",sans-serif;font-size:16px;line-height:1.75;color:#1d1d1f;padding:12px 4px;margin:0;word-wrap:break-word;}
        h1{font-size:24px;font-weight:700;margin:12px 0 6px}
        h2{font-size:20px;font-weight:700;margin:10px 0 5px}
        h3{font-size:18px;font-weight:600;margin:8px 0 4px}
        p{margin:0 0 8px}
        /* 列表样式与 Mac 对齐：蓝色标记；Mac 以扁平 <li data-level="n"> 存层级，这里按层级缩进。
           无序：一级实心 •，子级空心 ○；有序：1. → a. → i.（用 CSS 计数器逐级编号，标记不进正文 HTML） */
        ul,ol{list-style:none;margin:0 0 4px;padding:0 0 0 8px}
        /* min-height：空列表项（刚按回车）也要占一行，否则绝对定位的标记会叠到下一块上 */
        li{position:relative;margin:0;padding-left:26px;line-height:1.3;min-height:1.3em}
        li::before{position:absolute;left:4px;top:0;color:#2e7cf6;font-weight:400;line-height:inherit}
        li[data-level="1"]{margin-left:28px}
        li[data-level="2"]{margin-left:56px}
        li[data-level="3"]{margin-left:84px}
        li[data-level="4"]{margin-left:112px}
        li[data-level="5"]{margin-left:140px}
        li[data-level="6"]{margin-left:168px}
        li[data-level="7"]{margin-left:196px}
        /* 项目符号用 CSS 画圆而不用字形：实心 / 空心严格同大小，左缘也能和有序序号对齐 */
        ul>li::before{content:"";box-sizing:border-box;width:7px;height:7px;border-radius:50%;background:#2e7cf6;border:1.2px solid #2e7cf6;left:5px;top:7px}
        ul>li[data-level]::before,ul ul>li::before{background:transparent}
        ol>li{counter-increment:n0;counter-reset:n1 n2}
        ol>li::before{content:counter(n0) ".";left:4px}
        ol>li[data-level="1"]{counter-increment:n1;counter-reset:n2}
        ol>li[data-level="1"]::before{content:counter(n1,lower-alpha) "."}
        ol>li[data-level="2"],ol>li[data-level="3"],ol>li[data-level="4"],ol>li[data-level="5"],ol>li[data-level="6"],ol>li[data-level="7"]{counter-increment:n2;counter-reset:none}
        ol>li[data-level="2"]::before,ol>li[data-level="3"]::before,ol>li[data-level="4"]::before,ol>li[data-level="5"]::before,ol>li[data-level="6"]::before,ol>li[data-level="7"]::before{content:counter(n2,lower-roman) "."}
        blockquote{border-left:3px solid #1a9e5c;padding:4px 10px;margin:8px 0;color:#86868b;background:#f7faf8;}
        pre{background:#f5f5f7;padding:10px;border-radius:6px;font-family:monospace;white-space:pre-wrap;}
        img{max-width:100%;border-radius:6px;}
        table{border-collapse:collapse;margin:8px 0;width:100%;}
        td,th{border:1px solid #d9dadf;padding:6px 10px;min-width:40px;height:calc(2.5em - 2px);vertical-align:top;word-break:keep-all;overflow-wrap:normal;}
        td>p,th>p{margin:0;min-height:1.75em}
        td[data-align="center"]{text-align:center}
        td[data-align="right"]{text-align:right}
        td[data-align="justify"]{text-align:justify}
        /* 键盘弹起时（.kb）给正文尾部留出空间，否则最后几行滚不到键盘上方 */
        body.kb{padding-bottom:45vh}
    """.trimIndent()
    // 光标跟随脚本。必须放 <head>：保存正文取的是 document.body.innerHTML，
    // 脚本若混在 body 里会被当成正文持久化，还会同步到 Mac / Windows 端。
    val caretJs = """
        (function(){
          var MARGIN = 72;      // 光标与可视区底部保持的距离
          var pending = false;
          function caretRect(){
            var sel = window.getSelection();
            if (!sel || sel.rangeCount === 0) return null;
            var range = sel.getRangeAt(0);
            var rects = range.getClientRects();
            if (rects && rects.length) {
              var lr = rects[rects.length - 1];
              if (lr.height || lr.width) return lr;   // 空单元格里常是全 0 矩形，不能直接用
            }
            var r = range.getBoundingClientRect();
            if (r && (r.height || r.width)) return r;
            // 空单元格/空段落里光标没有文本矩形，退回到所在元素的矩形（表格里点空格子时常见）
            var n = sel.anchorNode;
            if (n && n.nodeType === 3) n = n.parentNode;
            while (n && n !== document.body && n.getBoundingClientRect) {
              var er = n.getBoundingClientRect();
              if (er && er.height) return er;
              n = n.parentNode;
            }
            return (r && r.top) ? r : null;
          }
          function ensureCaretVisible(){
            pending = false;
            var r = caretRect();
            if (!r) return;
            // 表格较宽时布局视口会被撑大（innerHeight 大于屏幕真正可见的高度），
            // 必须用 visualViewport 才知道键盘上方实际可见的区间
            var vv = window.visualViewport;
            var top = vv ? vv.offsetTop : 0;
            var vh = vv ? vv.height : (window.innerHeight || document.documentElement.clientHeight);
            var margin = Math.min(MARGIN, vh * 0.25);
            var bottom = top + vh;
            if (r.bottom > bottom - margin) window.scrollBy(0, r.bottom - (bottom - margin));
            else if (r.top < top + 12) window.scrollBy(0, r.top - (top + 12));
          }
          window.__caretIntoView = ensureCaretVisible;
          function schedule(){
            if (pending) return;
            pending = true;
            setTimeout(ensureCaretVisible, 40);
          }
          document.addEventListener('selectionchange', schedule);
          var editTimer = null;
          document.addEventListener('input', function(){
            schedule();
            // 只有真正的正文输入才通知原生切「保存」按钮；200ms 合并，避免每个字符都刷
            if (editTimer) clearTimeout(editTimer);
            editTimer = setTimeout(function(){
              try { console.log('__TONOTE_EDITED__'); } catch(e) {}
            }, 200);
          });
          document.addEventListener('keyup', schedule);
          document.addEventListener('focusin', schedule);
          document.addEventListener('click', schedule);
          // 点在单元格内边距/空白处时，Chromium 常把光标落到相邻格或无反应；
          // 这里直接把光标放进被点的单元格末尾
          document.addEventListener('click', function(e){
            var t = e.target;
            if (!t || (t.tagName !== 'TD' && t.tagName !== 'TH')) return;
            var host = t.lastElementChild || t;
            var range = document.createRange();
            range.selectNodeContents(host);
            range.collapse(false);
            var sel = window.getSelection();
            sel.removeAllRanges();
            sel.addRange(range);
          });
          // WebView 被键盘压小后 Chromium 不会自己把光标滚进来，靠 resize 兜一次；
          // 同时按高度突变判断键盘开合，切换尾部留白
          var lastH = window.innerHeight;
          window.addEventListener('resize', function(){
            var h = window.innerHeight;
            if (document.body){
              if (h < lastH - 60) document.body.classList.add('kb');
              else if (h > lastH + 60) document.body.classList.remove('kb');
            }
            lastH = h;
            setTimeout(ensureCaretVisible, 120);
            setTimeout(ensureCaretVisible, 320);
          });
        })();
    """.trimIndent()
    return "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1,maximum-scale=1\"><style>$css</style><script>$caretJs</script></head><body contenteditable=\"$editable\">${body}</body></html>"
}
