namespace Tonote.App;

/// <summary>
/// WebView2 里运行的受控 HTML 编辑器。CSS 与 Mac 端 RichTextBridge / 编辑器设计稿 1:1：
/// 正文 #47474A / 14px / 行高 1.35、标题 40/32/24/18、引用绿竖线、代码块圆角、
/// 列表标记蓝、表格 100pt 列宽与 #D8D9DE 边框、图片最大 480px。
/// 浏览器 contenteditable 会产出 div / font / tbody / 绝对路径图片，
/// 这里在 JS 侧先规整成三端约定的受控标签集，C# 侧再用 RichTextHtmlCodec 校验一遍。
/// </summary>
public static class EditorHtml
{
    public const string Content = """
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<title>同笔记编辑器</title>
<style>
  :root { color-scheme: light; }
  * { box-sizing: border-box; }
  html, body { margin: 0; padding: 0; height: 100%; background: #FFFFFF; }
  body {
    font-family: "Microsoft YaHei UI", "PingFang SC", "Segoe UI", Inter, sans-serif;
    color: #47474A;
    -webkit-font-smoothing: antialiased;
    text-rendering: optimizeLegibility;
    scroll-behavior: smooth;
  }
  #editor {
    outline: none; min-height: 100%;
    padding: 8px 24px 96px;
    font-size: 14px; line-height: 1.35;
    letter-spacing: .005em;
    max-width: 680px;
    caret-color: #1A9E5C;
    text-wrap: pretty;
  }
  ::selection { background: #CFE9D9; color: #1D1D1F; }
  #editor[contenteditable="false"] { background: #F8FCFA; }
  #editor:empty::before {
    content: "开始写点什么…"; color: #A1A1A6;
    animation: tn-fade .25s ease;
  }
  @keyframes tn-fade { from { opacity: 0; } to { opacity: 1; } }
  /* 细滚动条：与外层 Avalonia 9px 滚动条同一视觉 */
  ::-webkit-scrollbar { width: 9px; height: 9px; }
  ::-webkit-scrollbar-track { background: transparent; }
  ::-webkit-scrollbar-thumb {
    background: #C9CCD4; border-radius: 9px; border: 2px solid #FFFFFF;
  }
  ::-webkit-scrollbar-thumb:hover { background: #A1A1A6; }
  p, div { margin: 0 0 3px; min-height: 1.2em; }
  h1 { font-size: 40px; margin: 18px 0 8px; line-height: 1.2; }
  h2 { font-size: 32px; margin: 15px 0 6px; line-height: 1.25; }
  h3 { font-size: 24px; margin: 12px 0 5px; line-height: 1.3; }
  h4 { font-size: 18px; margin: 10px 0 4px; line-height: 1.3; }
  h5 { font-size: 16px; margin: 10px 0 4px; line-height: 1.3; }
  h6 { font-size: 14px; margin: 10px 0 4px; line-height: 1.3; }
  h1, h2, h3, h4, h5, h6 {
    font-weight: 700; color: #1D1D1F;
    letter-spacing: -.02em;
  }
  blockquote {
    margin: 6px 0; padding: 6px 12px;
    border-left: 3px solid #1A9E5C; border-radius: 0 6px 6px 0;
    background: #F7FAF8; color: #86868B; font-size: 13.5px;
  }
  pre {
    margin: 4px 0; padding: 10px 12px;
    background: #F5F5F7; border: 1px solid #ECECEF; border-radius: 6px;
    font-family: Consolas, "Courier New", monospace;
    white-space: pre-wrap; font-size: 12.5px; line-height: 1.7;
  }
  /* 列表层级与 Mac / Android 对齐：扁平 <li data-level="n"> 存层级，不嵌套 <ul>。
     Tab/Shift+Tab 改 data-level（0-3，见 keydown），这里按层级缩进 + 切编号体系（1.→a.→i.）。
     标记用 CSS 自绘、不进正文 HTML，data-level 属性由清洗白名单保留。 */
  ul, ol { list-style: none; margin: 6px 0; padding-left: 8px; }
  /* min-height：刚回车出的空列表项也占一行，否则绝对定位的标记会叠到下一块 */
  li { position: relative; margin: 0; padding-left: 22px; line-height: 1.3; min-height: 1.3em; }
  li::before { position: absolute; left: 4px; top: 0; color: #2E7CF6; line-height: inherit; }
  li[data-level="1"] { margin-left: 28px; }
  li[data-level="2"] { margin-left: 56px; }
  li[data-level="3"] { margin-left: 84px; }
  li[data-level="4"] { margin-left: 112px; }
  li[data-level="5"] { margin-left: 140px; }
  li[data-level="6"] { margin-left: 168px; }
  li[data-level="7"] { margin-left: 196px; }
  /* 无序：一级实心、子级空心圆点，同字形同尺寸（left/top 按 Windows 14px 字号微调） */
  ul > li::before {
    content: ""; box-sizing: border-box; width: 6px; height: 6px;
    border-radius: 50%; background: #2E7CF6; border: 1.2px solid #2E7CF6; left: 5px; top: 5.5px;
  }
  ul > li[data-level]::before { background: transparent; }
  /* 待办复选框：li[data-checked] 用方框替代圆点；未勾选=空方框，已勾选=true=绿底白勾。
     data-checked 存在即「待办项」，值仅表示勾选态。方框用 ::before 自绘，不进正文。 */
  li[data-checked]::before {
    content: ""; box-sizing: border-box; width: 14px; height: 14px;
    border-radius: 3px; border: 1.4px solid #9AA0A6; background: #FFFFFF;
    left: 2px; top: 2px; cursor: pointer;
  }
  li[data-checked="true"]::before {
    content: ""; background-color: #1A9E5C; border-color: #1A9E5C;
    background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 14 14'%3E%3Cpath d='M3 7.2 L5.8 10 L11 4.2' fill='none' stroke='%23fff' stroke-width='1.8' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E");
    background-repeat: no-repeat; background-position: center; background-size: 10px 10px;
  }
  li[data-checked="true"] { color: #9AA0A6; text-decoration: line-through; text-decoration-color: #C9CCD4; }
  /* 有序：1. → a. → i.，CSS 计数器逐级编号，标记不进正文 */
  ol > li { counter-increment: n0; counter-reset: n1 n2; }
  ol > li::before { content: counter(n0) "."; left: 4px; }
  ol > li[data-level="1"] { counter-increment: n1; counter-reset: n2; }
  ol > li[data-level="1"]::before { content: counter(n1, lower-alpha) "."; }
  ol > li[data-level="2"], ol > li[data-level="3"], ol > li[data-level="4"],
  ol > li[data-level="5"], ol > li[data-level="6"], ol > li[data-level="7"] { counter-increment: n2; counter-reset: none; }
  ol > li[data-level="2"]::before, ol > li[data-level="3"]::before, ol > li[data-level="4"]::before,
  ol > li[data-level="5"]::before, ol > li[data-level="6"]::before, ol > li[data-level="7"]::before { content: counter(n2, lower-roman) "."; }
  /* W-08：三端契约是「满宽为默认、不写属性；data-fullwidth="0" 才是固定宽」 */
  table {
    border-collapse: collapse; table-layout: fixed;
    width: 100%;
    margin: 20px 0 10px; margin-left: 16px;
  }
  table[data-fullwidth="0"] { width: auto; }
  table[data-fullwidth="0"] td, table[data-fullwidth="0"] th { width: 100px; min-width: 100px; }
  td, th {
    border: 1px solid #D8D9DE; padding: 6px 10px;
    min-width: 40px; vertical-align: top;
    line-height: 1.3;
    transition: background-color .12s ease;
  }
  td:hover, th:hover { background: #FAFCFB; }
  td[data-align="center"], th[data-align="center"] { text-align: center; }
  td[data-align="right"], th[data-align="right"] { text-align: right; }
  td[data-align="justify"], th[data-align="justify"] { text-align: justify; }
  td[data-valign="middle"], th[data-valign="middle"] { vertical-align: middle; }
  td[data-valign="bottom"], th[data-valign="bottom"] { vertical-align: bottom; }
  img {
    max-width: 480px; height: auto; border-radius: 6px;
    box-shadow: 0 1px 3px rgba(20,20,22,.10);
  }
  a {
    color: #1A73E6; text-decoration: underline;
    text-underline-offset: 2px; text-decoration-thickness: 1px;
  }
  hr { border: none; border-top: 1px solid #EFEFF2; margin: 18px 0; }
  /* 单元格角标：光标落在 td/th 内时，贴着该格右上角显示一枚朝下小箭头。
     定位用 fixed + getBoundingClientRect，滚动 / 改窗宽都会重算。 */
  #tnCellHandle {
    position: fixed; display: none;
    width: 14px; height: 11px; padding: 0; min-height: 0;
    align-items: center; justify-content: center;
    background: rgba(255,255,255,.96);
    border: 1px solid #D8D9DE; border-radius: 3px;
    box-shadow: 0 1px 3px rgba(20,20,22,.12);
    color: #6E6E73; cursor: pointer;
    z-index: 10002; line-height: 1;
  }
  #tnCellHandle:hover { background: #E6F4EC; border-color: #1A9E5C; color: #1A9E5C; }
  /* 单元格右缘 / 下缘的整条分割线：光标在格内才出现，hover 时整条线变深，
     提示拖的是整列宽 / 整行高，而不是只拖当前格的一小段。 */
  .tn-resize {
    position: fixed; display: none; z-index: 10001;
    background: transparent; min-height: 0;
  }
  .tn-resize::after {
    content: ""; position: absolute; background: transparent;
    border-radius: 0; opacity: 1;
  }
  /* 命中区给宽一点方便拖拽，但视觉上只画 1px 的整条线 */
  #tnColHandle { width: 9px; cursor: col-resize; }
  #tnColHandle::after { left: 4px; top: 0; bottom: 0; width: 1px; }
  #tnRowHandle { height: 9px; cursor: row-resize; }
  #tnRowHandle::after { top: 4px; left: 0; right: 0; height: 1px; }
  .tn-resize:hover::after { background: #1A9E5C; }
  .tn-resize.dragging::after { background: #126C3E; }
  /* 角标菜单：行/列操作 + 20 色底色，样式沿用 Windows 浮层（白底、淡绿 hover）。 */
  #tnCellMenu {
    position: fixed; display: none;
    z-index: 10002; min-width: 172px;
    max-height: 78vh; overflow-y: auto;
    background: #FFFFFF; border: 1px solid #E5E5EA;
    border-radius: 10px; box-shadow: 0 8px 24px rgba(0,0,0,.14), 0 1px 3px rgba(0,0,0,.08);
    padding: 6px; font-size: 12.5px; color: #1D1D1F;
  }
  .tn-menu-item {
    display: block; width: 100%; text-align: left;
    padding: 6px 10px; border: 0; border-radius: 5px;
    background: transparent; color: inherit;
    font: inherit; white-space: nowrap; cursor: pointer;
  }
  .tn-menu-item:hover { background: #E6F4EC; }
  .tn-menu-sep { height: 1px; min-height: 0; background: #EFEFF2; margin: 0 2px; }
  .tn-menu-label { padding: 4px 10px 2px; color: #86868B; font-size: 11px; }
  .tn-color-grid {
    display: grid; grid-template-columns: repeat(5, 20px);
    gap: 3px; padding: 3px 10px 5px;
  }
  .tn-color-chip {
    width: 20px; height: 20px; padding: 0;
    border: 1px solid #D8D9DE; border-radius: 4px; cursor: pointer;
  }
  .tn-color-chip:hover { outline: 2px solid #1A9E5C; outline-offset: 1px; }
  /* 删除整表的二次确认：DOM 浮层，避免再开原生窗口带来焦点/闪烁 */
  #tnConfirm {
    position: fixed; inset: 0; display: none;
    align-items: center; justify-content: center;
    background: rgba(0,0,0,.28); z-index: 10003;
  }
  .tn-confirm-card {
    width: 268px; padding: 18px;
    background: #FFFFFF; border: 1px solid #E5E5EA;
    border-radius: 12px; box-shadow: 0 12px 32px rgba(0,0,0,.20);
    font-size: 13px; color: #1D1D1F;
  }
  .tn-confirm-title { font-size: 14px; font-weight: 600; margin-bottom: 8px; }
  .tn-confirm-msg { color: #6E6E73; line-height: 1.5; margin-bottom: 16px; }
  .tn-confirm-actions { display: flex; justify-content: flex-end; gap: 8px; }
  .tn-confirm-btn {
    border-radius: 6px; padding: 6px 14px;
    font: inherit; font-size: 12.5px; cursor: pointer;
    border: 1px solid #D8D9DE; background: #FFFFFF; color: #47474A;
  }
  .tn-confirm-btn:hover { background: #F5F5F7; }
  .tn-confirm-btn.danger { background: #E5484D; border-color: #E5484D; color: #FFFFFF; }
  .tn-confirm-btn.danger:hover { background: #D63B40; }
  #tnLoading {
    position: fixed; top: 8px; left: 50%; transform: translateX(-50%);
    display: none; align-items: center; gap: 6px;
    padding: 5px 12px; border-radius: 999px;
    background: rgba(255,255,255,0.94); box-shadow: 0 1px 6px rgba(0,0,0,0.15);
    font-size: 12px; color: #8A8F98; z-index: 10; pointer-events: none;
  }
  #tnLoading.on { display: flex; }
  #tnLoading i {
    width: 6px; height: 6px; border-radius: 50%; background: #069F21;
    animation: tnDot 1.2s infinite ease-in-out both;
  }
  #tnLoading i:nth-child(2) { animation-delay: 0.2s; }
  #tnLoading i:nth-child(3) { animation-delay: 0.4s; }
  @keyframes tnDot { 0%, 80%, 100% { opacity: 0.25; transform: scale(0.8); } 40% { opacity: 1; transform: scale(1.2); } }
</style>
</head>
<body>
<div id="tnLoading"><i></i><i></i><i></i></div>
<div id="editor" contenteditable="true" spellcheck="false"></div>
<div id="tnCellHandle" title="表格操作">
  <svg viewBox="0 0 16 16" width="7" height="7" aria-hidden="true">
    <path d="M4 7l4 4 4-4" fill="none" stroke="currentColor" stroke-width="1.6"
          stroke-linecap="round" stroke-linejoin="round"></path>
  </svg>
</div>
<div id="tnColHandle" class="tn-resize" title="拖动调整列宽"></div>
<div id="tnRowHandle" class="tn-resize" title="拖动调整行高"></div>
<div id="tnCellMenu"></div>
<div id="tnConfirm">
  <div class="tn-confirm-card">
    <div class="tn-confirm-title">删除整个表格</div>
    <div class="tn-confirm-msg">删除后无法恢复，确定要删除这个表格吗？</div>
    <div class="tn-confirm-actions">
      <button type="button" class="tn-confirm-btn" id="tnConfirmCancel">取消</button>
      <button type="button" class="tn-confirm-btn danger" id="tnConfirmOk">删除</button>
    </div>
  </div>
</div>
<script>
(function () {
  var editor = document.getElementById('editor');
  var timer = null;
  // W-09：加载基线。只有内容真的变了才 post changed，
  // 否则打开旧 Markdown 笔记仅失焦 / 切换也会被 C# 升级为 richText 并改写原稿。
  var baseline = '';
  var loadToken = 0;
  var loadingBar = document.getElementById('tnLoading');
  var loadingContent = false;

  var MAP = { div: 'p', b: 'strong', i: 'em', strike: 's', del: 's', article: 'p', section: 'p' };
  var UNWRAP = { tbody: 1, thead: 1, tfoot: 1, colgroup: 1 };
  // W-42：Core 解码不认 hr，JS 白名单也不保留，避免保存后静默丢块
  var BLOCK = { p: 1, h1: 1, h2: 1, h3: 1, h4: 1, h5: 1, h6: 1, blockquote: 1, pre: 1, ul: 1, ol: 1, table: 1 };
  var ATTRS = {
    img: ['src', 'width', 'height'], a: ['href'], span: ['style'],
    table: ['data-widths', 'data-heights', 'data-fullwidth'],
    // W-10：td/th 的 style 必须保留，否则 Mac 老笔记的 style="background-color:#…" 一编辑就丢底色。
    // Core 的 RichTextTableCodec.BackgroundHex 已兼容 style，清洗时把 background-color 归一化为 data-bg。
    td: ['data-align', 'data-valign', 'data-bg', 'style'], th: ['data-align', 'data-valign', 'data-bg', 'style'], li: ['data-level', 'data-checked']
  };
  var SIZES = { '1': 11, '2': 12, '3': 13, '4': 14, '5': 16, '6': 18, '7': 40 };

  function post(payload) {
    if (window.chrome && window.chrome.webview) window.chrome.webview.postMessage(payload);
  }
  // W-19：任何失败都必须可见，绝不静默 return
  function fail(title, reason, category) {
    post({ type: 'failure', title: title || '操作失败', reason: reason || '未知原因', category: category || 'editor' });
  }
  function diag(category, message) {
    post({ type: 'log', category: category || 'editor', message: message || '' });
  }
  function safeUrl(url) {
    try {
      var u = new URL(url, location.href);
      return u.protocol === 'http:' || u.protocol === 'https:' || u.protocol === 'mailto:';
    } catch (e) { return false; }
  }

  function cleanStyle(raw) {
    var keep = [];
    (raw || '').split(';').forEach(function (piece) {
      var at = piece.indexOf(':');
      if (at < 0) return;
      var key = piece.slice(0, at).trim().toLowerCase();
      var value = piece.slice(at + 1).trim();
      if (key === 'font-size' || key === 'color' || key === 'background-color') {
        if (value && value !== 'transparent') keep.push(key + ':' + value);
      }
    });
    return keep.join(';');
  }

  // W-10：把单元格 style 里的 background-color 归一化为 data-bg 契约属性，
  // 其余颜色 / 字号声明不写盘（默认色与引用灰由 Core 的 Encode 再兜一层）。
  function cellBackground(styleText) {
    if (!styleText) return null;
    var match = /(?:^|;)\s*background-color\s*:\s*([^;]+)/i.exec(styleText);
    if (!match) return null;
    var value = match[1].trim();
    if (!value || value === 'transparent') return null;
    var m = /^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?\s*\)$/i.exec(value);
    if (m) {
      if (m[4] !== undefined && parseFloat(m[4]) <= 0.01) return null;
      return '#' + [m[1], m[2], m[3]].map(function (n) {
        return ('0' + parseInt(n, 10).toString(16)).slice(-2);
      }).join('').toUpperCase();
    }
    return value.toUpperCase();
  }

  function copyAttrs(source, target) {
    var tag = target.tagName.toLowerCase();
    var allowed = ATTRS[tag] || [];
    allowed.forEach(function (name) {
      var value = source.getAttribute(name);
      if (value === null) return;
      if (name === 'style') {
        if (tag === 'td' || tag === 'th') {
          var bg = cellBackground(value);
          if (bg) target.setAttribute('data-bg', bg);
          return; // 单元格 style 不原样写出，只留 data-bg / data-align
        }
        value = cleanStyle(value);
        if (!value) return;
      }
      if (name === 'src') {
        var at = value.indexOf('attachments/');
        if (at >= 0) value = value.substring(at).replace(/\\/g, '/');
        // W-10：非 attachments/ 的 src（blob:/data:/file:///绝对路径）原样保留，
        // 交给 C# SaveHtml 在写盘前转存为附件；无法转存则整篇拒写并报错。
      }
      target.setAttribute(name, value);
    });
  }

  function appendConverted(target, source) {
    for (var i = 0; i < source.childNodes.length; i++) {
      var child = convert(source.childNodes[i]);
      if (child) target.appendChild(child);
    }
  }

  function convert(node) {
    if (node.nodeType === 3) return document.createTextNode(node.nodeValue);
    if (node.nodeType !== 1) return null;
    var tag = node.tagName.toLowerCase();
    if (UNWRAP[tag]) {
      var frag = document.createDocumentFragment();
      appendConverted(frag, node);
      return frag;
    }
    if (tag === 'font' || tag === 'tt') {
      var span = document.createElement('span');
      var css = [];
      var color = node.getAttribute('color');
      if (color) css.push('color:' + color);
      var size = node.getAttribute('size');
      if (size) css.push('font-size:' + (SIZES[size] || 14) + 'px');
      var styled = cleanStyle(node.getAttribute('style'));
      if (styled) css.push(styled);
      if (css.length) span.setAttribute('style', css.join(';'));
      appendConverted(span, node);
      return span;
    }
    var mapped = MAP[tag] || tag;
    var out = document.createElement(mapped);
    copyAttrs(node, out);
    appendConverted(out, node);
    return out;
  }

  function clean() {
    var holder = document.createElement('div');
    for (var i = 0; i < editor.childNodes.length; i++) {
      // 块与块之间的换行（Encode 的块分隔符）是纯空白文本节点，不是内容：
      // 若包成 <p>\n</p> 写回，每保存一次空段落就翻倍，笔记会越存越大。
      var raw = editor.childNodes[i];
      if (raw.nodeType === 3 && !/[^\r\n]/.test(raw.nodeValue)) continue;
      var item = convert(raw);
      if (!item) continue;
      if (item.nodeType === 1 && BLOCK[item.tagName.toLowerCase()]) {
        holder.appendChild(item);
        continue;
      }
      var paragraph = holder.lastChild;
      if (!paragraph || paragraph.__tnParagraph !== true) {
        paragraph = document.createElement('p');
        paragraph.__tnParagraph = true;
        holder.appendChild(paragraph);
      }
      paragraph.appendChild(item);
    }
    return holder.innerHTML;
  }

  function changed() {
    if (loadingContent) return;
    if (timer) clearTimeout(timer);
    timer = setTimeout(function () {
      var html = clean();
      if (html === baseline) return; // 没有真实内容变化，不触发保存
      post({ type: 'changed', html: html });
    }, 350);
  }

  // data-widths / data-heights 是跨端受控属性：这里只负责把它们渲染成 CSS 尺寸，
  // 拖拽结束时也只改这两个属性，写盘仍由 Core 的 RichTextTableCodec 归一化。
  function numberList(raw) {
    if (!raw) return [];
    return raw.split(',').map(function (piece) {
      var value = parseFloat(piece);
      return isFinite(value) && value > 0 ? value : 0;
    });
  }

  function formatNumbers(values) {
    return values.map(function (value) {
      return value.toFixed(1).replace(/\.0$/, '');
    }).join(',');
  }

  function columnWidths(table) {
    var firstRow = table.querySelector('tr');
    if (!firstRow) return [];
    return Array.prototype.map.call(firstRow.children, function (cell) {
      return cell.getBoundingClientRect().width;
    });
  }

  function rowHeights(table) {
    var rows = table.querySelectorAll('tr');
    var heights = numberList(table.getAttribute('data-heights'));
    return Array.prototype.map.call(rows, function (row, index) {
      return heights[index] || row.getBoundingClientRect().height;
    });
  }

  function applyTableGeometry() {
    var tables = editor.querySelectorAll('table');
    for (var t = 0; t < tables.length; t++) {
      var table = tables[t];
      var rows = table.querySelectorAll('tr');
      if (!rows.length) continue;
      var columnCount = rows[0].children.length;
      var weights = numberList(table.getAttribute('data-widths'));
      var fullWidth = table.getAttribute('data-fullwidth') !== '0';
      for (var r = 0; r < rows.length; r++) {
        var cells = rows[r].children;
        for (var c = 0; c < cells.length; c++) {
          if (weights.length === columnCount && weights.every(function (w) { return w > 0; })) {
            cells[c].style.width = fullWidth
              ? (weights[c] * 100).toFixed(3) + '%'
              : (weights[c] * 100 * columnCount).toFixed(1) + 'px';
          } else {
            cells[c].style.width = '';
          }
          cells[c].style.minWidth = '40px';
        }
      }
      var heights = numberList(table.getAttribute('data-heights'));
      for (var r2 = 0; r2 < rows.length; r2++) {
        for (var c2 = 0; c2 < rows[r2].children.length; c2++) {
          rows[r2].children[c2].style.height = heights[r2]
            ? heights[r2].toFixed(1) + 'px' : '';
        }
      }
    }
  }

  function applyCellStyles() {
    var cells = editor.querySelectorAll('td[data-bg], td[data-align], td[data-valign], th[data-bg], th[data-align], th[data-valign]');
    for (var i = 0; i < cells.length; i++) {
      var bg = cells[i].getAttribute('data-bg');
      var align = cells[i].getAttribute('data-align');
      var valign = cells[i].getAttribute('data-valign');
      if (bg) cells[i].style.backgroundColor = bg;
      if (align) cells[i].style.textAlign = align;
      cells[i].style.verticalAlign = valign || 'top';
    }
    applyTableGeometry();
  }

  editor.addEventListener('input', changed);
  // 打字 / execCommand 走浏览器原生 undo，自建表格撤销栈让位
  editor.addEventListener('input', function () { undoPending = false; });
  // 点击编辑区获得焦点时通知宿主关闭工具条浮窗（浮窗 NOACTIVATE 后无失焦事件，靠这里补点外部关闭）
  editor.addEventListener('focus', function () { post({ type: 'editorFocus' }); });
  editor.addEventListener('blur', function () {
    if (loadingContent) return;
    if (timer) clearTimeout(timer);
    var html = clean();
    if (html === baseline) return; // W-09：仅失焦不算编辑，不写盘
    post({ type: 'changed', html: html });
  });
  editor.addEventListener('paste', function (event) {
    event.preventDefault();
    var data = event.clipboardData || window.clipboardData;
    // W-19：图片粘贴链路（W-15）未接通前，至少不能静默丢图——给出可见错误并记格式清单。
    var formats = [];
    if (data && data.types) {
      for (var i = 0; i < data.types.length; i++) formats.push(data.types[i]);
      var hasImage = false;
      if (data.items) {
        for (var j = 0; j < data.items.length; j++) {
          if ((data.items[j].type || '').indexOf('image/') === 0) hasImage = true;
        }
      }
      if (hasImage) {
        diag('paste', '图片粘贴被拦截，剪贴板格式：' + formats.join(', '));
        fail('操作失败', '暂不支持直接粘贴图片，请使用工具条的「插入图片」按钮选择文件。', 'paste');
        return;
      }
    }
    var text = data ? data.getData('text/plain') : '';
    document.execCommand('insertText', false, text);
    changed();
  });
  editor.addEventListener('click', function (event) {
    // 待办复选框：点击落在 li[data-checked] 左侧方框区域时切换勾选（方框由 ::before 自绘）。
    var li = event.target && event.target.nodeType === 1 ? event.target : (event.target && event.target.parentNode);
    while (li && li !== editor && (!li.tagName || li.tagName.toLowerCase() !== 'li')) li = li.parentNode;
    if (li && li !== editor && li.hasAttribute('data-checked')) {
      var rect = li.getBoundingClientRect();
      var paddingBoxEnd = rect.left + 22; // 方框在 li 左侧 padding 区内
      if (event.clientX <= paddingBoxEnd) {
        event.preventDefault();
        snapshotUndo();
        li.setAttribute('data-checked', li.getAttribute('data-checked') === 'true' ? 'false' : 'true');
        changed();
        return;
      }
    }
    // W-18：链接不在编辑器内导航，改由系统浏览器打开（协议白名单由 C# 侧再验一次）
    var node = event.target;
    while (node && node !== editor && (!node.tagName || node.tagName.toLowerCase() !== 'a')) node = node.parentNode;
    if (!node || node === editor) return;
    var href = node.getAttribute('href');
    if (!href) return;
    event.preventDefault();
    post({ type: 'openExternal', url: href });
  });
  function currentItem() {
    var selection = window.getSelection();
    var node = selection && selection.anchorNode;
    while (node && node.nodeType !== 1) node = node.parentNode;
    return node && node.closest ? node.closest('li') : null;
  }
  var KNOWN_SIZES = [11, 12, 13, 14, 15, 16, 18, 20, 24, 28, 32, 40];
  function reportState() {
    try {
      var selection = window.getSelection();
      var node = selection && selection.anchorNode
        ? (selection.anchorNode.nodeType === 1 ? selection.anchorNode : selection.anchorNode.parentNode)
        : editor;
      var px = node ? parseInt(window.getComputedStyle(node).fontSize, 10) : 14;
      if (KNOWN_SIZES.indexOf(px) < 0) px = 14;
      post({ type: 'toolbarState', state: {
        bold: document.queryCommandState('bold'),
        italic: document.queryCommandState('italic'),
        underline: document.queryCommandState('underline'),
        strikeThrough: document.queryCommandState('strikeThrough'),
        fontSize: String(px),
        inTable: !!currentCell()
      }});
      post({ type: 'wordCount', count: (editor.innerText || '').replace(/\s/g, '').length });
    } catch (ignored) {}
  }
  editor.addEventListener('keyup', reportState);
  editor.addEventListener('mouseup', reportState);

  editor.addEventListener('keydown', function (event) {
    var key = (event.key || '').toLowerCase();
    var mod = event.ctrlKey || event.metaKey;
    // 自建表格撤销栈优先：没有待撤销的表格操作时，交回浏览器原生 undo（打字/格式化）
    if (mod && !event.altKey && !event.shiftKey && key === 'z' && applyUndo()) {
      event.preventDefault();
      return;
    }
    if (mod && !event.altKey && (key === 'b' || key === 'i' || key === 'u' || key === 's')) {
      event.preventDefault();
      var cmd = key === 'b' ? 'bold' : key === 'i' ? 'italic' : key === 'u' ? 'underline' : 'strikeThrough';
      document.execCommand(cmd);
      changed();
      reportState();
      return;
    }
    if (mod && !event.altKey && key === 'k') {
      event.preventDefault(); post({ type: 'command', name: 'insertLink' }); return;
    }
    if (mod && !event.altKey && key === 's') {
      event.preventDefault(); post({ type: 'command', name: 'save' }); return;
    }
    if (mod && event.shiftKey && key === 'v') {
      event.preventDefault(); post({ type: 'command', name: 'pastePlain' }); return;
    }
    if (event.key === 'F5') {
      event.preventDefault(); post({ type: 'command', name: 'sync' }); return;
    }
    if (event.key === 'Escape') {
      post({ type: 'command', name: 'escape' }); return;
    }
    if (event.key === 'Tab') {
      var cell = currentCell();
      if (cell) {
        event.preventDefault();
        var cells = cell.closest('table').querySelectorAll('td, th');
        var index = Array.prototype.indexOf.call(cells, cell);
        var next = cells[index + (event.shiftKey ? -1 : 1)];
        if (next) { next.focus(); placeCaret(next); }
        else { window.tn.insertRow(); }
        return;
      }
      var item = currentItem();
      if (item) {
        event.preventDefault();
        var level = parseInt(item.getAttribute('data-level') || '0', 10) + (event.shiftKey ? -1 : 1);
        level = Math.max(0, Math.min(3, level)); // 与 Mac changeListLevel 一致：0-3
        // 三端契约：0 级不写 data-level（Mac codec / Android 均如此），否则会被子级 CSS 当空心点
        if (level === 0) item.removeAttribute('data-level');
        else item.setAttribute('data-level', String(level));
        changed();
      }
      return;
    }
    if (event.key === 'Enter' && !mod && !event.altKey) {
      // 引用块内回车只换行、不另起引用；后续退出引用请点工具条「引用」。
      var quote = currentBlockElement();
      var selection = window.getSelection();
      if (quote && quote.tagName.toLowerCase() === 'blockquote' &&
          selection && selection.rangeCount && selection.isCollapsed) {
        event.preventDefault();
        var textRange = selection.getRangeAt(0);
        textRange.deleteContents();
        var breakNode = document.createElement('br');
        textRange.insertNode(breakNode);
        textRange.setStartAfter(breakNode);
        textRange.collapse(true);
        selection.removeAllRanges();
        selection.addRange(textRange);
        changed();
        reportState();
        return;
      }
    }
    if (event.key === 'Backspace') {
      var li = currentItem();
      if (li && window.getSelection().isCollapsed && li.textContent.trim() === '') {
        event.preventDefault();
        document.execCommand('outdent');
        changed();
      }
    }
  });

  function placeCaret(node) {
    var range = document.createRange();
    range.selectNodeContents(node);
    range.collapse(true);
    var selection = window.getSelection();
    selection.removeAllRanges();
    selection.addRange(range);
  }

  try { document.execCommand('styleWithCSS', false, false); } catch (ignored) {}

  function currentCell() {
    var selection = window.getSelection();
    if (!selection || !selection.anchorNode) return null;
    var node = selection.anchorNode;
    while (node && node.nodeType !== 1) node = node.parentNode;
    while (node && node !== editor) {
      var tag = node.tagName ? node.tagName.toLowerCase() : '';
      if (tag === 'td' || tag === 'th') return node;
      node = node.parentNode;
    }
    return null;
  }

  function currentRow() {
    var cell = currentCell();
    return cell ? cell.parentNode : null;
  }

  // 从任意节点往上找到所属的 td/th
  function cellOf(node) {
    while (node && node.nodeType !== 1) node = node.parentNode;
    while (node && node !== editor) {
      var tag = node.tagName ? node.tagName.toLowerCase() : '';
      if (tag === 'td' || tag === 'th') return node;
      node = node.parentNode;
    }
    return null;
  }

  // 选区跨多个单元格时返回拖选矩形内的全部 td/th（含 drag 反向选择）；
  // 只有一个光标 / 选区在同一格内 / 跨表时退回单格，保证旧行为不变。
  function selectedCells() {
    var sel = window.getSelection();
    if (!sel || !sel.anchorNode) return [];
    var anchor = cellOf(sel.anchorNode);
    if (!anchor) return [];
    var focus = sel.focusNode ? cellOf(sel.focusNode) : null;
    if (!focus || focus === anchor) return [anchor];
    var table = anchor.closest('table');
    if (!table || focus.closest('table') !== table) return [anchor];
    var rows = table.querySelectorAll('tr');
    var ar = anchor.parentNode, fr = focus.parentNode;
    var ri1 = Array.prototype.indexOf.call(rows, ar);
    var ri2 = Array.prototype.indexOf.call(rows, fr);
    var ci1 = Array.prototype.indexOf.call(ar.children, anchor);
    var ci2 = Array.prototype.indexOf.call(fr.children, focus);
    if (ri1 < 0 || ri2 < 0 || ci1 < 0 || ci2 < 0) return [anchor];
    var r0 = Math.min(ri1, ri2), r1 = Math.max(ri1, ri2);
    var c0 = Math.min(ci1, ci2), c1 = Math.max(ci1, ci2);
    var result = [];
    for (var r = r0; r <= r1; r++) {
      for (var c = c0; c <= c1; c++) {
        if (rows[r].children[c]) result.push(rows[r].children[c]);
      }
    }
    return result.length ? result : [anchor];
  }

  // ── 表格操作的撤销栈 ────────────────────────────────────────────────
  // 浏览器的原生 undo 只记录 execCommand / 打字，角标菜单用 DOM API 改表格不进栈，
  // 所以这里自建快照栈。快照同时记住光标所在表格与单元格序号，撤销后把光标放回去。
  var undoStack = [];
  var undoPending = false;

  function snapshotUndo() {
    try {
      var cell = currentCell();
      var table = cell && cell.closest ? cell.closest('table') : null;
      var tableIndex = table
        ? Array.prototype.indexOf.call(editor.querySelectorAll('table'), table) : -1;
      var cellIndex = table && cell
        ? Array.prototype.indexOf.call(table.querySelectorAll('td, th'), cell) : -1;
      undoStack.push({ html: clean(), tableIndex: tableIndex, cellIndex: cellIndex });
      if (undoStack.length > 50) undoStack.shift();
      undoPending = true;
    } catch (ignored) {}
  }

  function applyUndo() {
    if (!undoPending || !undoStack.length) return false;
    var snap = undoStack.pop();
    undoPending = undoStack.length > 0;
    editor.innerHTML = snap.html;
    applyCellStyles();
    var table = snap.tableIndex >= 0 ? editor.querySelectorAll('table')[snap.tableIndex] : null;
    var cell = table && snap.cellIndex >= 0
      ? table.querySelectorAll('td, th')[snap.cellIndex] : null;
    if (cell) placeCaret(cell);
    updateCellHandle();
    changed();
    return true;
  }

  // ── 单元格右上角小箭头菜单 ──────────────────────────────────────────
  // 光标落在 td/th 内才出现；菜单把原先「插入表格」里的行/列操作与「单元格对齐」
  // 里的对齐、底色合并到一处。所有动作仍走 window.tn 的既有方法，写盘契约不变。
  var CELL_COLORS = [
    ['白', '#FFFFFF'], ['灰', '#F2F2F4'], ['深灰', '#D8D9DE'], ['石墨', '#B9BCC5'], ['铅', '#8E929B'],
    ['肤', '#FBE4D6'], ['奶黄', '#FCEFB4'], ['浅绿', '#DCEFD8'], ['浅青', '#D6EFF0'], ['浅蓝', '#D9E6F8'],
    ['炭', '#5B5B60'], ['银', '#8B8F98'], ['紫', '#7A5AF8'], ['品红', '#C86DD7'], ['红', '#E5484D'],
    ['橙', '#F59E42'], ['黄', '#F7CE46'], ['绿', '#35A45A'], ['青', '#2EB3AB'], ['蓝', '#2F7BEE'],
  ];
  var cellHandle = document.getElementById('tnCellHandle');
  var colHandle = document.getElementById('tnColHandle');
  var rowHandle = document.getElementById('tnRowHandle');
  var cellMenu = document.getElementById('tnCellMenu');
  var menuCell = null; // 打开菜单时锁定的单元格，避免点击菜单后选区漂移

  function menuVisible() { return cellMenu.style.display === 'block'; }

  function hideCellHandles() {
    cellHandle.style.display = 'none';
    colHandle.style.display = 'none';
    rowHandle.style.display = 'none';
  }

  function updateCellHandle() {
    var cell = currentCell();
    if (!cell || loadingContent || editor.getAttribute('contenteditable') === 'false') {
      hideCellHandles();
      return;
    }
    var rect = cell.getBoundingClientRect();
    // 单元格已滚出可视区就别把箭头钉在视口边上
    if (rect.bottom < 0 || rect.top > window.innerHeight
        || rect.right < 0 || rect.left > window.innerWidth) {
      hideCellHandles();
      return;
    }
    // 贴单元格右上角内侧：右缘往左 18px、上缘往下 3px（角标 14×11）
    cellHandle.style.left = Math.max(0, rect.right - 18) + 'px';
    cellHandle.style.top = Math.max(0, rect.top + 3) + 'px';
    cellHandle.style.display = 'flex';
    // 右缘 / 下缘的整条分割线：贯穿整张表，hover 时整条变深，表示拖整列 / 整行。
    // 命中区 9px 便于抓取，视觉线由 ::after 画在偏移 4px 处（即贴着单元格边）。
    var tableBox = cell.closest('table').getBoundingClientRect();
    colHandle.style.left = (rect.right - 4) + 'px';
    colHandle.style.top = tableBox.top + 'px';
    colHandle.style.height = tableBox.height + 'px';
    colHandle.style.display = 'block';
    rowHandle.style.top = (rect.bottom - 4) + 'px';
    rowHandle.style.left = tableBox.left + 'px';
    rowHandle.style.width = tableBox.width + 'px';
    rowHandle.style.display = 'block';
  }

  function closeCellMenu() {
    cellMenu.style.display = 'none';
    menuCell = null;
  }

  // 菜单项点击后把光标放回锁定单元格，确保 currentCell() 仍指向它。
  function restoreCellCaret() {
    if (!menuCell || !menuCell.parentNode) return;
    var sel = window.getSelection();
    var node = sel && sel.anchorNode;
    while (node && node.nodeType !== 1) node = node.parentNode;
    if (node && menuCell.contains(node)) return;
    placeCaret(menuCell);
  }

  function menuAction(fn) {
    return function () {
      restoreCellCaret();
      fn();
      closeCellMenu();
      updateCellHandle();
    };
  }

  function menuItem(label, click) {
    var button = document.createElement('button');
    button.type = 'button';
    button.className = 'tn-menu-item';
    button.textContent = label;
    // 阻止 mousedown 抢焦点：否则编辑区失焦，currentCell() 会拿不到单元格
    button.addEventListener('mousedown', function (e) { e.preventDefault(); });
    button.addEventListener('click', click);
    return button;
  }

  function menuSeparator() {
    var line = document.createElement('div');
    line.className = 'tn-menu-sep';
    return line;
  }

  // 删除整表的二次确认：记住打开菜单时的单元格，确认时把光标放回再执行删除。
  var confirmBox = document.getElementById('tnConfirm');
  var confirmCallback = null;

  function closeConfirm() {
    confirmBox.style.display = 'none';
    confirmCallback = null;
  }

  function openConfirm(callback) {
    confirmCallback = callback;
    confirmBox.style.display = 'flex';
  }

  var cancelButton = document.getElementById('tnConfirmCancel');
  var okButton = document.getElementById('tnConfirmOk');
  [cancelButton, okButton].forEach(function (button) {
    button.addEventListener('mousedown', function (e) { e.preventDefault(); });
  });
  cancelButton.addEventListener('click', closeConfirm);
  okButton.addEventListener('click', function () {
    var callback = confirmCallback;
    closeConfirm();
    if (callback) callback();
  });
  confirmBox.addEventListener('mousedown', function (e) {
    if (e.target === confirmBox) { e.preventDefault(); closeConfirm(); }
  });

  function buildCellMenu() {
    var groups = [
      [
        ['在上方插入行', function () { window.tn.insertRowAbove(); }],
        ['在下方插入行', function () { window.tn.insertRow(); }],
        ['在左侧插入列', function () { window.tn.insertColumnLeft(); }],
        ['在右侧插入列', function () { window.tn.insertColumn(); }],
      ],
      [
        ['删除当前行', function () { window.tn.removeRow(); }],
        ['删除当前列', function () { window.tn.removeColumn(); }],
        ['删除整个表格', function () {
          restoreCellCaret();
          var cell = menuCell;
          closeCellMenu();
          openConfirm(function () {
            if (!cell || !cell.parentNode) return;
            placeCaret(cell);
            window.tn.removeTable();
            updateCellHandle();
          });
        }],
      ],
    ];
    groups.forEach(function (group, groupIndex) {
      // 插入组与删除组之间加一条分割线（「删除当前行」之上）
      if (groupIndex > 0) cellMenu.appendChild(menuSeparator());
      group.forEach(function (pair) {
        cellMenu.appendChild(menuItem(pair[0], menuAction(pair[1])));
      });
    });

    // 对齐项不放进这里，避免菜单过长；仍可从工具条「单元格对齐」浮窗设置。
    cellMenu.appendChild(menuSeparator());
    var label = document.createElement('div');
    label.className = 'tn-menu-label';
    label.textContent = '单元格底色（20 色）';
    cellMenu.appendChild(label);
    var grid = document.createElement('div');
    grid.className = 'tn-color-grid';
    CELL_COLORS.forEach(function (pair) {
      var chip = document.createElement('button');
      chip.type = 'button';
      chip.className = 'tn-color-chip';
      chip.style.background = pair[1];
      chip.title = pair[0] + ' ' + pair[1];
      chip.addEventListener('mousedown', function (e) { e.preventDefault(); });
      chip.addEventListener('click', menuAction(function () {
        window.tn.setCellBackground(pair[1]);
      }));
      grid.appendChild(chip);
    });
    cellMenu.appendChild(grid);
    cellMenu.appendChild(menuItem('清除单元格底色', menuAction(function () {
      window.tn.setCellBackground('#FFFFFF');
    })));
  }

  function openCellMenu() {
    var cell = currentCell();
    if (!cell) return;
    menuCell = cell;
    restoreCellCaret();
    cellMenu.style.display = 'block';
    var hr = cellHandle.getBoundingClientRect();
    var mr = cellMenu.getBoundingClientRect();
    var vw = document.documentElement.clientWidth;
    var vh = document.documentElement.clientHeight;
    var x = hr.right - mr.width;   // 菜单右缘贴箭头右缘，向左展开
    var y = hr.bottom + 2;
    if (x < 4) x = 4;
    if (x + mr.width > vw - 4) x = vw - mr.width - 4;
    if (y + mr.height > vh - 4) {
      y = hr.top - mr.height - 2;  // 下方放不下则翻到箭头上方
      if (y < 4) y = 4;
    }
    cellMenu.style.left = x + 'px';
    cellMenu.style.top = y + 'px';
  }

  buildCellMenu();

  // ── 列宽 / 行高拖拽 ──────────────────────────────────────────────────
  // 列宽调整相邻两列、总宽不变，这样权重归一化后 repeat 渲染仍得到同样的像素宽。
  var dragState = null;

  function beginResize(kind, event) {
    var cell = currentCell();
    if (!cell) return;
    var table = cell.closest('table');
    if (!table) return;
    var row = cell.parentNode;
    var rows = table.querySelectorAll('tr');
    var colIndex = Array.prototype.indexOf.call(row.children, cell);
    var rowIndex = Array.prototype.indexOf.call(rows, row);
    if (colIndex < 0 || rowIndex < 0) return;
    dragState = {
      kind: kind, table: table, cell: cell,
      colIndex: colIndex, rowIndex: rowIndex,
      x: event.clientX, y: event.clientY,
      widths: columnWidths(table), heights: rowHeights(table),
      snapped: false, handle: kind === 'col' ? colHandle : rowHandle,
    };
    dragState.handle.classList.add('dragging');
    event.preventDefault();
    event.stopPropagation();
  }

  document.addEventListener('mousemove', function (event) {
    if (!dragState) return;
    var dx = event.clientX - dragState.x;
    var dy = event.clientY - dragState.y;
    if (!dragState.snapped && Math.abs(dragState.kind === 'col' ? dx : dy) < 2) return;
    if (!dragState.snapped) { snapshotUndo(); dragState.snapped = true; }

    if (dragState.kind === 'col') {
      var widths = dragState.widths.slice();
      var index = dragState.colIndex;
      var neighbor = index + 1 < widths.length ? index + 1 : index - 1;
      if (neighbor < 0) return;
      var min = 40;
      var delta = Math.max(-(widths[neighbor] - min),
                           Math.min(widths[index] - min, dx));
      if (Math.abs(delta) < 0.5) return;
      widths[index] += delta;
      widths[neighbor] -= delta;
      var total = widths.reduce(function (a, b) { return a + b; }, 0);
      if (total <= 0) return;
      dragState.table.setAttribute('data-widths', widths.map(function (width) {
        var weight = (width / total).toFixed(4).replace(/0+$/, '').replace(/\.$/, '');
        return weight;
      }).join(','));
    } else {
      var heights = dragState.heights.slice();
      var next = Math.max(24, heights[dragState.rowIndex] + dy);
      if (Math.abs(next - heights[dragState.rowIndex]) < 0.5) return;
      heights[dragState.rowIndex] = next;
      dragState.table.setAttribute('data-heights', formatNumbers(heights));
    }
    applyCellStyles();
  });

  document.addEventListener('mouseup', function () {
    if (!dragState) return;
    dragState.handle.classList.remove('dragging');
    var didChange = dragState.snapped;
    dragState = null;
    if (didChange) { applyCellStyles(); changed(); }
    updateCellHandle();
  });

  colHandle.addEventListener('mousedown', function (e) { beginResize('col', e); });
  rowHandle.addEventListener('mousedown', function (e) { beginResize('row', e); });

  cellHandle.addEventListener('mousedown', function (e) { e.preventDefault(); });
  cellHandle.addEventListener('click', function (e) {
    e.stopPropagation();
    if (menuVisible()) closeCellMenu(); else openCellMenu();
  });
  cellMenu.addEventListener('mousedown', function (e) { e.preventDefault(); });
  document.addEventListener('mousedown', function (e) {
    if (!menuVisible()) return;
    if (cellMenu.contains(e.target) || cellHandle.contains(e.target)) return;
    closeCellMenu();
  });
  document.addEventListener('keydown', function (e) {
    if (e.key !== 'Escape') return;
    if (confirmBox.style.display === 'flex') {
      e.preventDefault(); e.stopPropagation(); closeConfirm(); return;
    }
    if (menuVisible()) { e.stopPropagation(); closeCellMenu(); }
  }, true);
  document.addEventListener('selectionchange', updateCellHandle);
  document.addEventListener('scroll', function (e) {
    if (menuVisible() && !(e.target && cellMenu.contains(e.target))) closeCellMenu();
    updateCellHandle();
  }, true);
  window.addEventListener('resize', function () { closeCellMenu(); updateCellHandle(); });
  editor.addEventListener('keydown', function () { if (menuVisible()) closeCellMenu(); });
  editor.addEventListener('keyup', updateCellHandle);
  editor.addEventListener('mouseup', updateCellHandle);
  // 删除行 / 列 / 整表后 DOM 变化，箭头需随之消失或归位
  try {
    new MutationObserver(updateCellHandle).observe(editor, {
      childList: true, subtree: true,
      attributes: true, attributeFilter: ['contenteditable'],
    });
  } catch (ignored) {}

  // 光标所在的顶层块元素（p/h1..h6/blockquote/pre/ul/ol/table），用于段样式切换与状态同步。
  function currentBlockElement() {
    var sel = window.getSelection();
    if (!sel || !sel.anchorNode) return null;
    var block = sel.anchorNode.nodeType === 1 ? sel.anchorNode : sel.anchorNode.parentNode;
    while (block && block !== editor) {
      if (block.nodeType === 1 && BLOCK[block.tagName.toLowerCase()]) return block;
      block = block.parentNode;
    }
    return null;
  }

  // 按可见换行给块内文本编号：text 节点按字符计，<br> 算一个换行。
  // 光标偏移也用同一套计数，才能同时覆盖代码块里的 \n 和引用里的 <br>。
  function blockText(root) {
    var text = '';
    (function walk(node) {
      if (node.nodeType === 3) { text += node.nodeValue; return; }
      if (node.nodeType === 1 && node.tagName.toLowerCase() === 'br') { text += '\n'; return; }
      for (var i = 0; i < node.childNodes.length; i++) walk(node.childNodes[i]);
    })(root);
    return text;
  }

  function textPoint(root, offset) {
    var result = null;
    (function walk(node) {
      if (result || !node) return;
      if (node.nodeType === 3) {
        var length = node.nodeValue.length;
        if (offset <= length) result = { node: node, offset: offset };
        else offset -= length;
        return;
      }
      if (node.nodeType === 1 && node.tagName.toLowerCase() === 'br') {
        // Range 不能落在 <br> 的 offset=1，必须回到父节点用子节点下标定位。
        var index = Array.prototype.indexOf.call(node.parentNode.childNodes, node);
        if (offset <= 0) result = { node: node.parentNode, offset: index };
        else if (offset === 1) result = { node: node.parentNode, offset: index + 1 };
        else offset -= 1;
        return;
      }
      for (var i = 0; i < node.childNodes.length; i++) walk(node.childNodes[i]);
    })(root);
    return result || { node: root, offset: root.childNodes.length };
  }

  // 行尾分隔符已归后段，前段末尾留下的那个换行要去掉，否则块内会多一空行。
  function trimTrailingBreak(block) {
    var last = block.lastChild;
    if (!last) return;
    if (last.nodeType === 1 && last.tagName.toLowerCase() === 'br') {
      block.removeChild(last);
    } else if (last.nodeType === 3 && /\n$/.test(last.nodeValue)) {
      last.nodeValue = last.nodeValue.replace(/\n$/, '');
      if (!last.nodeValue) block.removeChild(last);
    }
  }

  // 把光标所在的一行移出代码块/引用块：当前行变成正文，其余行仍留在原块里。
  function blockLineToParagraph(block, range) {
    if (!range.collapsed || !block.parentNode) return false;
    var caret = range.cloneRange();
    caret.selectNodeContents(block);
    caret.setEnd(range.startContainer, range.startOffset);
    var beforeText = caret.cloneContents();
    var beforeLength = 0;
    (function count(node) {
      if (node.nodeType === 3) beforeLength += node.nodeValue.length;
      else if (node.nodeType === 1 && node.tagName.toLowerCase() === 'br') beforeLength += 1;
      for (var i = 0; i < node.childNodes.length; i++) count(node.childNodes[i]);
    })(beforeText);
    var text = blockText(block);
    var start = text.lastIndexOf('\n', beforeLength - 1) + 1;
    var end = text.indexOf('\n', beforeLength);
    if (end < 0) end = text.length;

    var lineRange = document.createRange();
    var lineStart = textPoint(block, start);
    var lineEnd = end === text.length ? { node: block, offset: block.childNodes.length } : textPoint(block, end);
    lineRange.setStart(lineStart.node, lineStart.offset);
    lineRange.setEnd(lineEnd.node, lineEnd.offset);
    var paragraph = document.createElement('p');
    paragraph.appendChild(lineRange.extractContents());

    var hasAfter = end < text.length;
    var afterFragment = null;
    if (hasAfter) {
      var afterRange = document.createRange();
      // 当前行与行尾分隔符已 extractContents 移除，后面内容从此时的 start+1 开始。
      var afterStart = textPoint(block, start + 1); // 跳过行尾的 \n 或 <br>
      afterRange.setStart(afterStart.node, afterStart.offset);
      afterRange.setEnd(block, block.childNodes.length);
      afterFragment = afterRange.extractContents();
    }
    trimTrailingBreak(block);
    if (afterFragment) block.appendChild(afterFragment);

    var parent = block.parentNode;
    // 最后一行移出后，原块已空：连块一起删掉，否则残留的绿竖线/灰底看着还像引用。
    var removeEmpty = !blockText(block).replace(/\s/g, '') && !block.querySelector('img');
    var insertAt = removeEmpty ? block.nextSibling : (start === 0 ? block : block.nextSibling);
    if (removeEmpty) parent.removeChild(block);
    parent.insertBefore(paragraph, insertAt);

    var point = textPoint(paragraph, Math.max(0, beforeLength - start));
    range.setStart(point.node, point.offset);
    range.collapse(true);
    return true;
  }

  // 切换段样式（标题/正文）时清掉当前块内所有 inline font-size，
  // 避免之前手动设的字号盖过标题 CSS 字号（h1 40 / h2 32 / h3 24 / h4 18 / 正文 14）。
  // 只清字号，保留 color / background-color 等其它行内样式（对齐 Mac 保留文字颜色）。
  function clearBlockInlineFontSize() {
    var block = currentBlockElement();
    if (!block || block === editor) return;
    var spans = block.querySelectorAll('span[style]');
    for (var i = 0; i < spans.length; i++) {
      var span = spans[i];
      var kept = [];
      (span.getAttribute('style') || '').split(';').forEach(function (piece) {
        var p = piece.trim();
        if (!p || p.toLowerCase().indexOf('font-size') === 0) return;
        kept.push(p);
      });
      if (kept.length) {
        span.setAttribute('style', kept.join(';'));
      } else {
        // 字号是唯一样式：展开 span 为纯文本，避免留下空壳
        while (span.firstChild) span.parentNode.insertBefore(span.firstChild, span);
        span.parentNode.removeChild(span);
      }
    }
  }

  // 行/列插入共用的实现：before=true 插到当前行列之前，false 插到之后。
  // 注意 tr 被浏览器包进隐式 tbody，必须用 row.parentNode 做 insertBefore。
  function insertRowAt(row, before) {
    var table = row.closest('table');
    if (!table) return;
    if (table.querySelectorAll('tr').length >= 32) {
      fail('操作失败', '表格最多 32 行。', 'table');
      diag('table', '撞到 32 行上限');
      return;
    }
    snapshotUndo();
    // 已有行高时给新行插一个当前行高，避免整张表的行高设置被清空
    var heights = numberList(table.getAttribute('data-heights'));
    if (heights.length) {
      var rowIndex = Array.prototype.indexOf.call(row.parentNode.querySelectorAll('tr'), row);
      heights.splice(before ? rowIndex : rowIndex + 1, 0, row.getBoundingClientRect().height);
      table.setAttribute('data-heights', formatNumbers(heights));
    }
    var source = Array.prototype.slice.call(row.querySelectorAll('td, th'));
    var fresh = document.createElement('tr');
    for (var i = 0; i < source.length; i++) {
      var cell = document.createElement('td');
      cell.innerHTML = '<p><br></p>';
        var align = source[i].getAttribute('data-align');
        var valign = source[i].getAttribute('data-valign');
        var bg = source[i].getAttribute('data-bg');
        if (align) cell.setAttribute('data-align', align);
        if (valign) cell.setAttribute('data-valign', valign);
        if (bg) cell.setAttribute('data-bg', bg);
      fresh.appendChild(cell);
    }
    row.parentNode.insertBefore(fresh, before ? row : row.nextSibling);
    applyCellStyles();
    changed();
  }

  function insertColumnAt(cell, before) {
    var table = cell.closest('table');
    if (!table) return;
    var rows = table.querySelectorAll('tr');
    if (rows.length && rows[0].children.length >= 100) {
      fail('操作失败', '表格最多 100 列。', 'table');
      diag('table', '撞到 100 列上限');
      return;
    }
    snapshotUndo();
    var index = Array.prototype.indexOf.call(cell.parentNode.children, cell);
    for (var i = 0; i < rows.length; i++) {
      var fresh = document.createElement('td');
      fresh.innerHTML = '<p><br></p>';
      // 新列统一沿用「光标所在列」的样式：无论左插还是右插，插入点旁边
      // 的既有格都是 rows[i].children[index]（当前行即光标格本身）。
      // 之前左插时因 adjacent === cell 被跳过、右插时误取 index-1，
      // 导致当前行新增格丢失底色/对齐。
      var sourceCell = rows[i].children[index];
      if (sourceCell) {
        var align = sourceCell.getAttribute('data-align');
        var valign = sourceCell.getAttribute('data-valign');
        var bg = sourceCell.getAttribute('data-bg');
        if (align) fresh.setAttribute('data-align', align);
        if (valign) fresh.setAttribute('data-valign', valign);
        if (bg) fresh.setAttribute('data-bg', bg);
      }
      rows[i].insertBefore(fresh, before ? rows[i].children[index] : (rows[i].children[index + 1] || null));
    }
    // 列数变化后旧权重失效，交回 Core 重新等分
    table.removeAttribute('data-widths');
    applyCellStyles();
    changed();
  }

  window.tn = {
    setContent: function (html, readOnly) {
      var token = ++loadToken;
      loadingBar.classList.remove('on');
      if (timer) clearTimeout(timer);
      var FIRST = 30, BATCH = 60;
      var tpl = document.createElement('template');
      tpl.innerHTML = html || '<p><br></p>';
      // 历史数据可能残留空引用块（只有换行、没有内容），它们会画出很矮的绿竖线。
      Array.prototype.forEach.call(tpl.content.querySelectorAll('blockquote'), function (quote) {
        if (!quote.textContent.replace(/\s/g, '') && !quote.querySelector('img')) quote.remove();
      });
      // 删掉空引用后留下的块间换行也一并去掉（clean() 保存时本来就会跳过它们）。
      Array.prototype.forEach.call(Array.prototype.slice.call(tpl.content.childNodes), function (node) {
        if (node.nodeType === 3 && !/[^\r\n]/.test(node.nodeValue)) node.parentNode.removeChild(node);
      });
      html = tpl.innerHTML;
      var nodes = Array.prototype.slice.call(tpl.content.childNodes);
      function show() {
        if (token === loadToken) editor.style.visibility = 'visible';
      }
      function reveal() {
        requestAnimationFrame(function () {
          requestAnimationFrame(show);
        });
        // 兜底：窗口被遮挡 / 最小化时 rAF 会暂停，不能让编辑区一直停在隐藏状态。
        setTimeout(show, 150);
      }
      function finish() {
        try {
          applyCellStyles();
          baseline = clean(); // W-09：此后仅有真实内容差异才 post changed
        } catch (e) {
          // 后处理出错也必须显示正文并解除载入状态，否则编辑区会一片空白。
          baseline = '';
          try { diag('editor', '笔记载入后处理失败：' + String(e && e.message || e)); } catch (_) { }
        }
        loadingContent = false;
        loadingBar.classList.remove('on');
        editor.contentEditable = readOnly ? 'false' : 'true';
        undoStack = []; undoPending = false;
        updateCellHandle();
        show();
        reveal();
        post({ type: 'loaded', html: baseline });
      }
      // 短笔记：一次写完。
      if (nodes.length <= FIRST) {
        editor.innerHTML = html || '<p><br></p>';
        finish();
        return;
      }
      // 长笔记：先写开头一部分并立刻显示，其余分批追加；追加期间只读且不触发保存。
      loadingContent = true;
      editor.contentEditable = 'false';
      editor.scrollTop = 0;
      editor.innerHTML = '';
      var index = 0;
      function append(count) {
        var frag = document.createDocumentFragment();
        for (var n = 0; n < count && index < nodes.length; n++, index++) frag.appendChild(nodes[index]);
        editor.appendChild(frag);
      }
      append(FIRST);
      loadingBar.classList.add('on');
      reveal();
      post({ type: 'partial' });
      (function step() {
        if (token !== loadToken) return;
        if (index >= nodes.length) { finish(); return; }
        try { append(BATCH); } catch (e) { index = nodes.length; }
        setTimeout(step, 0);
      })();
    },
    getHTML: clean,
    focus: function () { editor.focus(); },
    exec: function (command, value) {
      editor.focus();
      document.execCommand(command, false, value === undefined ? null : value);
      changed();
    },
    block: function (tag) {
      editor.focus();
      var selection = window.getSelection();
      var range = selection && selection.rangeCount ? selection.getRangeAt(0) : null;
      var current = currentBlockElement();
      // 代码块/引用再次点击时只把光标所在的「行」移出，前后行继续留在独立块里。
      // formatBlock 会把整个块转成 p，且在某些 Chromium 版本产生嵌套块。
      if ((tag === 'pre' || tag === 'blockquote') && current &&
          current.tagName.toLowerCase() === tag && range) {
        if (blockLineToParagraph(current, range)) {
          selection.removeAllRanges();
          selection.addRange(range);
          changed();
          reportState();
          return;
        }
      }
      var target = tag;
      document.execCommand('formatBlock', false, target);
      // 对齐 Mac applyBlockStyle：切标题时清掉旧 inline 字号，让标题 CSS 字号生效；
      // 字号基准随块样式走，用户之后仍可手动用字号菜单改。
      clearBlockInlineFontSize();
      changed();
      reportState(); // 字号工具条自动同步为标题对应字号（40/32/24/18/14）
    },
    setFontSize: function (px) {
      editor.focus();
      document.execCommand('fontSize', false, '7');
      var fonts = editor.querySelectorAll('font[size="7"]');
      for (var i = 0; i < fonts.length; i++) {
        var span = document.createElement('span');
        span.style.fontSize = px + 'px';
        while (fonts[i].firstChild) span.appendChild(fonts[i].firstChild);
        fonts[i].parentNode.replaceChild(span, fonts[i]);
      }
      changed();
    },
    insertImage: function (src) {
      editor.focus();
      document.execCommand('insertHTML', false, '<img src="' + src + '">');
      changed();
    },
    insertLink: function (url, text) {
      // W-18：白名单 + DOM API（不拼 HTML 字符串），避免 javascript: 注入与引号截断
      if (!safeUrl(url)) {
        fail('无法插入链接', '仅支持 http、https、mailto 协议，请输入有效的链接地址。', 'editor');
        return;
      }
      editor.focus();
      var anchor = document.createElement('a');
      anchor.setAttribute('href', url);
      anchor.textContent = text || url;
      var selection = window.getSelection();
      var range = selection && selection.rangeCount ? selection.getRangeAt(0) : null;
      if (range && editor.contains(range.commonAncestorContainer)) {
        range.deleteContents();
        range.insertNode(anchor);
        range.setStartAfter(anchor);
        range.collapse(true);
        selection.removeAllRanges();
        selection.addRange(range);
      } else {
        editor.appendChild(anchor);
      }
      changed();
    },
    toggleCheckbox: function () {
      editor.focus();
      var item = currentItem();
      // 已在待办项：直接切换勾选态。
      if (item && item.hasAttribute('data-checked')) {
        snapshotUndo();
        var next = item.getAttribute('data-checked') === 'true' ? 'false' : 'true';
        item.setAttribute('data-checked', next);
        changed();
        return;
      }
      // 否则：确保在无序列表项里，再标记为未勾选的待办项。
      if (!item || item.parentNode.tagName.toLowerCase() !== 'ul') {
        document.execCommand('insertUnorderedList', false, null);
        item = currentItem();
      }
      if (item) {
        snapshotUndo();
        item.setAttribute('data-checked', 'false');
        changed();
      }
    },
    insertTable: function (rows, cols) {
      // W-08：新建表默认固定宽（data-fullwidth="0"），每列 100px，不铺满笔记
      var html = '<table data-fullwidth="0">';
      for (var r = 0; r < rows; r++) {
        html += '<tr>';
        for (var c = 0; c < cols; c++) html += '<td style="width:100px"><p><br></p></td>';
        html += '</tr>';
      }
      html += '</table><p><br></p>';
      editor.focus();
      document.execCommand('insertHTML', false, html);
      applyCellStyles();
      changed();
    },
    insertRow: function () {
      var row = currentRow();
      if (!row) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      insertRowAt(row, false);
    },
    insertRowAbove: function () {
      var row = currentRow();
      if (!row) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      insertRowAt(row, true);
    },
    insertColumn: function () {
      var cell = currentCell();
      if (!cell) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      insertColumnAt(cell, false);
    },
    insertColumnLeft: function () {
      var cell = currentCell();
      if (!cell) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      insertColumnAt(cell, true);
    },
    removeRow: function () {
      var row = currentRow();
      if (!row) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      if (row.parentNode.querySelectorAll('tr').length <= 1) {
        fail('操作失败', '表格至少需要保留一行。', 'table');
        return;
      }
      snapshotUndo();
      var table = row.closest('table');
      var heights = numberList(table && table.getAttribute('data-heights'));
      if (heights.length) {
        var rowIndex = Array.prototype.indexOf.call(row.parentNode.querySelectorAll('tr'), row);
        heights.splice(rowIndex, 1);
        table.setAttribute('data-heights', formatNumbers(heights));
      }
      row.parentNode.removeChild(row);
      diag('table', '删除一行');
      changed();
    },
    removeColumn: function () {
      var cell = currentCell();
      if (!cell) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      var index = Array.prototype.indexOf.call(cell.parentNode.children, cell);
      var table = cell.closest('table');
      var rows = table.querySelectorAll('tr');
      if (rows[0].children.length <= 1) {
        fail('操作失败', '表格至少需要保留一列。', 'table');
        return;
      }
      snapshotUndo();
      for (var i = 0; i < rows.length; i++) {
        if (rows[i].children[index]) rows[i].removeChild(rows[i].children[index]);
      }
      table.removeAttribute('data-widths');
      applyCellStyles();
      diag('table', '删除一列');
      changed();
    },
    removeTable: function () {
      var cell = currentCell();
      if (!cell) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      var table = cell.closest('table');
      if (table && table.parentNode) {
        snapshotUndo();
        table.parentNode.removeChild(table);
        diag('table', '删除整表');
        changed();
      }
    },
    setFullWidth: function (value) {
      var cell = currentCell();
      if (!cell) return;
      var table = cell.closest('table');
      if (!table) return;
      snapshotUndo();
      // W-08：满宽=移除属性（契约默认），固定宽=写 "0"；"1" 是非法值
      if (value === '1' || value === 'full' || value === true) table.removeAttribute('data-fullwidth');
      else table.setAttribute('data-fullwidth', '0');
      applyCellStyles();
      changed();
    },
    setCellAlign: function (value) {
      var cells = selectedCells();
      if (!cells.length) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      snapshotUndo();
      // W-42：契约规定「左对齐＝不写属性」
      cells.forEach(function (cell) {
        if (value === 'left' || !value) cell.removeAttribute('data-align');
        else cell.setAttribute('data-align', value);
        cell.style.textAlign = value === 'left' ? '' : value;
      });
      changed();
    },
    setCellVAlign: function (value) {
      var cells = selectedCells();
      if (!cells.length) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      snapshotUndo();
      // 顶部是默认值，不写属性
      cells.forEach(function (cell) {
        if (value === 'top' || !value) cell.removeAttribute('data-valign');
        else cell.setAttribute('data-valign', value);
        cell.style.verticalAlign = value === 'top' ? '' : value;
      });
      changed();
    },
    setCellBackground: function (value) {
      var cells = selectedCells();
      if (!cells.length) { fail('操作失败', '请先把光标放到表格单元格内。', 'table'); return; }
      snapshotUndo();
      // W-42：清除底色＝移除属性，不写 data-bg="#FFFFFF"
      cells.forEach(function (cell) {
        if (!value || value === '#FFFFFF') cell.removeAttribute('data-bg');
        else cell.setAttribute('data-bg', value);
        cell.style.backgroundColor = !value || value === '#FFFFFF' ? '' : value;
      });
      changed();
    }
  };

  post({ type: 'ready' });
})();
</script>
</body>
</html>
""";
}
