import re, sys

src = open("report.tex", encoding="utf-8").read()
body = src.split("\\maketitle", 1)[1].split("\\begin{thebibliography}", 1)[0]
# drop tables and figures entirely (tables, captions, labels)
body = re.sub(r"\\begin\{table\}.*?\\end\{table\}", " ", body, flags=re.S)
body = re.sub(r"\\begin\{figure\}.*?\\end\{figure\}", " ", body, flags=re.S)
# drop the word-count line itself
body = re.sub(r"\\noindent\\textbf\{Word count:\}.*", " ", body, flags=re.S)
# drop cite/ref/label arguments
body = re.sub(r"\\(cite|ref|label|includegraphics|vspace|hspace)\*?(\[[^\]]*\])?\{[^}]*\}", " ", body)
# keep heading text
body = re.sub(r"\\(sub)?section\{([^}]*)\}", r" \2 ", body)
# keep text of formatting commands
for cmd in ["textbf", "texttt", "emph", "textasciitilde"]:
    body = re.sub(r"\\" + cmd + r"\{([^{}]*)\}", lambda m: " " + ("~" if cmd == "textasciitilde" else m.group(1)) + " ", body)
# math: drop $, keep content; drop math commands
body = body.replace("$", " ")
for cmd in ["times", "chi", "approx", "pm", "le", "ge", "rightarrow", "to"]:
    body = re.sub(r"\\" + cmd + r"\b", " ", body)
body = re.sub(r"\\[a-zA-Z]+\*?", " ", body)          # remaining commands
body = re.sub(r"\\[{}\\]", " ", body)                # escaped braces / backslash
body = body.replace("{", " ").replace("}", " ").replace("~", " ").replace("%", " ")
body = body.replace("--", "-").replace("``", " ").replace("''", " ")
body = re.sub(r"\s+", " ", body).strip()

words = re.findall(r"[A-Za-z0-9]+(?:[-'][A-Za-z0-9]+)*", body)
print("WORDCOUNT", len(words))
if len(sys.argv) > 1 and sys.argv[1] == "dump":
    print(body[:3000])
