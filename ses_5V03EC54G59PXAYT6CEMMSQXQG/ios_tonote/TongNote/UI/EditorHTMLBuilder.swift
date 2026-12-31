import Foundation

enum EditorHTMLBuilder {
    static func build(body: String, editable: Bool) -> String {
        // editor.html 位于 attachments/ 下；只授予 attachments 目录读取权限，
        // 避免正文中的异常内容访问 token、同步游标等本地文件。
        let renderBody = body
            .replacingOccurrences(of: "src=\"attachments/", with: "src=\"../attachments/")
            .replacingOccurrences(of: "src='attachments/", with: "src='../attachments/")
        let css = """
        *{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
        html,body{margin:0;padding:0;background:#fff}
        body{font-family:-apple-system,"PingFang SC",sans-serif;font-size:16px;line-height:1.75;color:#1d1d1f;padding:12px 16px 90px;word-wrap:break-word;outline:none}
        h1{font-size:24px;font-weight:700;margin:12px 0 6px}
        h2{font-size:20px;font-weight:700;margin:10px 0 5px}
        h3{font-size:18px;font-weight:600;margin:8px 0 4px}
        p{margin:0 0 8px}
        ul,ol{list-style:none;margin:0 0 4px;padding:0 0 0 8px}
        li{position:relative;margin:0;padding-left:26px;line-height:1.55;min-height:1.55em}
        li::before{position:absolute;left:4px;top:0;color:#2e7cf6;font-weight:400;line-height:inherit}
        li[data-level="1"]{margin-left:28px}
        li[data-level="2"]{margin-left:56px}
        li[data-level="3"]{margin-left:84px}
        li[data-level="4"]{margin-left:112px}
        ul>li::before{content:"";box-sizing:border-box;width:7px;height:7px;border-radius:50%;background:#2e7cf6;border:1.2px solid #2e7cf6;left:5px;top:8px}
        ul>li[data-level="2"]::before,ul>li[data-level="3"]::before,ul>li[data-level="4"]::before{background:transparent}
        ol{counter-reset:n0}
        ol>li{counter-increment:n0;counter-reset:n1 n2}
        ol>li::before{content:counter(n0) ".";left:4px}
        ol>li[data-level="1"]{counter-increment:n1;counter-reset:n2}
        ol>li[data-level="1"]::before{content:counter(n1,lower-alpha) "."}
        ol>li[data-level="2"],ol>li[data-level="3"],ol>li[data-level="4"]{counter-increment:n2;counter-reset:none}
        ol>li[data-level="2"]::before,ol>li[data-level="3"]::before,ol>li[data-level="4"]::before{content:counter(n2,lower-roman) "."}
        blockquote{border-left:3px solid #1a9e5c;padding:4px 10px;margin:8px 0;color:#86868b;background:#f7faf8}
        pre{background:#f5f5f7;padding:10px;border-radius:6px;font-family:ui-monospace,Menlo,monospace;white-space:pre-wrap}
        code{font-family:ui-monospace,Menlo,monospace}
        img{max-width:100%;height:auto;border-radius:6px;display:block;margin:4px 0}
        table{border-collapse:collapse;margin:8px 0;width:100%}
        table[data-fullwidth="0"]{width:auto}
        td,th{border:1px solid #d9dadf;padding:6px 10px;min-width:54px;vertical-align:top;word-break:break-word}
        td>p,th>p{margin:0;min-height:1.75em}
        td[data-align="center"]{text-align:center}
        td[data-align="right"]{text-align:right}
        td[data-align="justify"]{text-align:justify}
        body[contenteditable="false"]{color:#1d1d1f}
        """
        let script = """
        (function(){
          function postEdited(){
            try { window.webkit.messageHandlers.tonote.postMessage('edited'); } catch(e) {}
          }
          var editTimer = null;
          document.addEventListener('input', function(){
            if(editTimer) clearTimeout(editTimer);
            editTimer = setTimeout(postEdited, 200);
          });
          function caretRect(){
            var sel = window.getSelection();
            if(!sel || sel.rangeCount === 0) return null;
            var range = sel.getRangeAt(0);
            var rects = range.getClientRects();
            if(rects && rects.length){
              var last = rects[rects.length - 1];
              if(last.height || last.width) return last;
            }
            var rect = range.getBoundingClientRect();
            if(rect && (rect.height || rect.width)) return rect;
            var node = sel.anchorNode;
            if(node && node.nodeType === 3) node = node.parentNode;
            while(node && node !== document.body && node.getBoundingClientRect){
              var er = node.getBoundingClientRect();
              if(er && er.height) return er;
              node = node.parentNode;
            }
            return null;
          }
          window.__caretIntoView = function(){
            var rect = caretRect();
            if(!rect) return;
            var margin = 72;
            if(rect.bottom > window.innerHeight - margin){
              window.scrollBy(0, rect.bottom - (window.innerHeight - margin));
            } else if(rect.top < 12){
              window.scrollBy(0, rect.top - 12);
            }
          };
          document.addEventListener('selectionchange', function(){
            setTimeout(window.__caretIntoView, 40);
          });
          document.addEventListener('keyup', function(){
            setTimeout(window.__caretIntoView, 40);
          });
          document.addEventListener('click', function(e){
            var target = e.target;
            if(!target || (target.tagName !== 'TD' && target.tagName !== 'TH')) return;
            var host = target.lastElementChild || target;
            var range = document.createRange();
            range.selectNodeContents(host);
            range.collapse(false);
            var sel = window.getSelection();
            sel.removeAllRanges();
            sel.addRange(range);
          });
        })();
        """
        let editableValue = editable ? "true" : "false"
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>\(css)</style>
        <script>\(script)</script>
        </head>
        <body contenteditable="\(editableValue)" spellcheck="false">\(renderBody)</body>
        </html>
        """
    }
}
