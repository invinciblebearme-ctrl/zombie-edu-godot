class_name Questions
extends RefCounted
## zombie-edu와 같은 문제 파일 형식: 문제,정답,오답1,오답2,오답3,해설 (첫 줄은 제목 줄)

static func load_file(path: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("문제 파일을 열 수 없습니다: " + path)
		return out
	var text := f.get_as_text().trim_prefix("﻿")
	for row in _rows(text):
		if row.is_empty() or row[0] == "문제":
			continue
		while row.size() < 6:
			row.append("")
		var wrongs: Array[String] = []
		for i in range(2, 5):
			if row[i] != "":
				wrongs.append(row[i])
		if row[0] == "" or row[1] == "" or wrongs.is_empty():
			continue
		out.append({"text": row[0], "answer": row[1], "wrongs": wrongs, "explanation": row[5]})
	return out


# 따옴표("…, …")와 "" 이스케이프를 지원하는 작은 CSV 읽기
static func _rows(text: String) -> Array:
	var rows: Array = []
	var row: Array[String] = []
	var cell := ""
	var quoted := false
	var i := 0
	while i < text.length():
		var c := text[i]
		if quoted:
			if c == '"':
				if i + 1 < text.length() and text[i + 1] == '"':
					cell += '"'
					i += 1
				else:
					quoted = false
			else:
				cell += c
		elif c == '"':
			quoted = true
		elif c == ",":
			row.append(cell.strip_edges())
			cell = ""
		elif c == "\n" or c == "\r":
			if c == "\r" and i + 1 < text.length() and text[i + 1] == "\n":
				i += 1
			row.append(cell.strip_edges())
			cell = ""
			if not (row.size() == 1 and row[0] == ""):
				rows.append(row)
			row = []
		else:
			cell += c
		i += 1
	if cell != "" or not row.is_empty():
		row.append(cell.strip_edges())
		rows.append(row)
	return rows
