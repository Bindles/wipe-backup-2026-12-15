/**
 * Fixtures — one short, idiomatic snippet per language in Strata's allowlist.
 *
 * These are inputs only: the scope stacks come from Shiki's real grammars
 * during verification, not from anything written here. They are chosen to reach
 * as many map roles as possible (comments, types, decorators, interpolations,
 * regexes, property keys, tags/attributes, markup, diff states, errors), so a
 * rule that never fires over this set is a rule that has nothing to prove.
 */
export const FIXTURES = [
  { lang: 'typescript', code: [
    "// comment",
    "import { readFileSync } from 'node:fs'",
    "const LIMIT: number = 42",
    "interface Shape { area(): number }",
    "class Circle implements Shape {",
    "  constructor(private readonly r: number) {}",
    "  area(): number { return Math.PI * this.r ** 2 }",
    "}",
    "const pattern = /^\\d+(\\.\\d+)?$/",
    "console.log(`area=${LIMIT}`, pattern.test('3.14'))",
  ].join('\n') },

  { lang: 'shellscript', code: [
    "#!/usr/bin/env bash",
    "# comment",
    "LIMIT=42",
    "for file in *.log; do",
    "  if [[ -f \"$file\" ]]; then",
    "    printf '%s\\n' \"${file}\"",
    "  fi",
    "done",
    "echo \"done: $?\"",
  ].join('\n') },

  { lang: 'json', code: [
    "{",
    "  \"name\": \"maps\",",
    "  \"count\": 12,",
    "  \"enabled\": true,",
    "  \"missing\": null,",
    "  \"nested\": { \"path\": \"a\\n b\", \"list\": [1, 2] }",
    "}",
  ].join('\n') },

  { lang: 'python', code: [
    "# comment",
    "import os",
    "from typing import Iterable",
    "MAX = 3.14",
    "class Node:",
    "    \"\"\"docstring line\"\"\"",
    "    def __init__(self, value: int) -> None:",
    "        self.value = value",
    "    def walk(self) -> Iterable[int]:",
    "        return range(self.value)",
    "path = f\"{os.getcwd()}/{MAX}\"",
    "pattern = r'^\\\\d+$'",
  ].join('\n') },

  { lang: 'ruby', code: [
    "# comment",
    "require 'json'",
    "MAX = 10",
    "class Greeter",
    "  attr_reader :name",
    "  def initialize(name)",
    "    @name = name",
    "  end",
    "  def greet",
    "    puts \"hi #{name}\", :symbol",
    "  end",
    "end",
  ].join('\n') },

  { lang: 'go', code: [
    "// comment",
    "package main",
    'import ("fmt"; "math")',
    "const Limit = 42",
    "type Shape interface { Area() float64 }",
    "type Circle struct { r float64 }",
    "func (c Circle) Area() float64 { return math.Pi * c.r * c.r }",
    "func main() { fmt.Println(Circle{1}.Area()) }",
  ].join('\n') },

  { lang: 'rust', code: [
    "// comment",
    "use std::fmt::Debug;",
    "const LIMIT: i32 = 42;",
    "trait Shape { fn area(&self) -> f64; }",
    "struct Circle { r: f64 }",
    "impl Shape for Circle { fn area(&self) -> f64 { self.r * self.r } }",
    "fn main() { println!(\"{} {}\", LIMIT, \"text\"); }",
  ].join('\n') },

  { lang: 'java', code: [
    "// comment",
    "package com.example;",
    "import java.util.List;",
    "public class Circle implements Shape {",
    "  private static final int LIMIT = 42;",
    "  private final double r;",
    "  public Circle(double r) { this.r = r; }",
    "  public double area() { return Math.PI * r * r; }",
    "}",
  ].join('\n') },

  { lang: 'c', code: [
    "// comment",
    "#include <stdio.h>",
    "#define LIMIT 42",
    "typedef struct { int x; } Point;",
    "int main(void) {",
    "  Point p = { LIMIT, 0 };",
    "  printf(\"%d %s\\n\", p.x, \"text\");",
    "  return 0;",
    "}",
  ].join('\n') },

  { lang: 'cpp', code: [
    "// comment",
    "#include <string>",
    "namespace geo {",
    "  class Circle {",
    "   public:",
    "    explicit Circle(double r) : r_(r) {}",
    "    double area() const { return 3.14159 * r_ * r_; }",
    "  };",
    "}",
  ].join('\n') },

  { lang: 'csharp', code: [
    "// comment",
    "using System;",
    "public sealed class Circle : Shape {",
    "  public const int Limit = 42;",
    "  public double R { get; set; }",
    "  public double Area() => Math.PI * R * R;",
    "}",
  ].join('\n') },

  { lang: 'kotlin', code: [
    "// comment",
    "package geo",
    "const val LIMIT = 42",
    "class Circle(private val r: Double) : Shape {",
    "  override fun area(): Double = Math.PI * r * r",
    "}",
  ].join('\n') },

  { lang: 'swift', code: [
    "// comment",
    "import Foundation",
    "let LIMIT = 42",
    "struct Circle: Shape {",
    "  let r: Double",
    "  func area() -> Double { .pi * r * r }",
    "}",
  ].join('\n') },

  { lang: 'php', code: [
    "<?php",
    "// comment",
    "const LIMIT = 42;",
    "class Circle implements Shape {",
    "  public function __construct(private float $r) {}",
    "  public function area(): float { return pi() * $this->r * $this->r; }",
    "}",
    'echo "area: {$limit}";',
  ].join('\n') },

  { lang: 'yaml', code: [
    "# comment",
    "service:",
    "  name: maps",
    "  port: 8080",
    "  enabled: true",
    "  tags: [alpha, beta]",
    "  block: |",
    "    plain scalar line",
  ].join('\n') },

  { lang: 'toml', code: [
    "# comment",
    "[package]",
    'name = "maps"',
    "count = 12",
    "flag = true",
    "[package.dependencies]",
    "shiki = \">= 1.0\"",
  ].join('\n') },

  { lang: 'ini', code: [
    "; comment",
    "[core]",
    "autocrlf = true",
    "pager = less",
    "[user]",
    "name = bindl",
  ].join('\n') },

  { lang: 'dotenv', code: [
    "# comment",
    "PORT=8080",
    "DATABASE_URL=postgres://localhost/db",
    "DEBUG=false",
  ].join('\n') },

  { lang: 'markdown', code: [
    "# Heading",
    "",
    "> quote line",
    "",
    "- **bold** and *italic*",
    "- second item with `inline code`",
    "",
    "[link text](https://example.com)",
    "",
    "```ts",
    "const x = 1",
    "```",
  ].join('\n') },

  { lang: 'mdx', code: [
    "# Heading",
    "",
    "<Component prop=\"value\">child</Component>",
    "",
    "- item with *emphasis*",
  ].join('\n') },

  { lang: 'html', code: [
    "<!doctype html>",
    '<html lang="en">',
    '  <head><meta charset="utf-8"></head>',
    '  <body class="page" data-role="main">',
    "    <a href=\"#top\" id=\"link\">jump</a>",
    "    <!-- comment -->",
    "  </body>",
    "</html>",
  ].join('\n') },

  { lang: 'css', code: [
    "/* comment */",
    ":root { --shiki-token-keyword: #b12f42; }",
    "@media (max-width: 600px) {",
    "  .card:hover {",
    "    color: #222a35;",
    "    border-radius: 4px;",
    "  }",
    "}",
  ].join('\n') },

  { lang: 'scss', code: [
    "// comment",
    "$radius: 4px;",
    ".card {",
    "  & > .title { color: #222a35; }",
    "  @include shadow(2px);",
    "}",
  ].join('\n') },

  { lang: 'sql', code: [
    "-- comment",
    "SELECT id, name FROM events WHERE count > 12;",
    "INSERT INTO events (id, name) VALUES (1, 'row');",
    "CREATE TABLE events (id INTEGER PRIMARY KEY);",
  ].join('\n') },

  { lang: 'xml', code: [
    "<?xml version=\"1.0\"?>",
    "<!-- comment -->",
    "<root attr=\"value\">",
    "  <child type=\"leaf\">text</child>",
    "</root>",
  ].join('\n') },

  { lang: 'lua', code: [
    "-- comment",
    "local LIMIT = 42",
    "local function area(r) return math.pi * r * r end",
    "print(area(2), \"text\", string.format(\"%d\", LIMIT))",
  ].join('\n') },

  { lang: 'powershell', code: [
    "# comment",
    "$limit = 42",
    "function Get-Area($r) { [math]::Pi * $r * $r }",
    "if ($limit -gt 10) { Write-Host \"value: $limit\" }",
  ].join('\n') },

  { lang: 'haskell', code: [
    "-- comment",
    "module Main where",
    "limit = 42 :: Int",
    "area :: Double -> Double",
    "area r = pi * r * r",
    "main = print (area 2)",
  ].join('\n') },

  { lang: 'elixir', code: [
    "# comment",
    "defmodule Circle do",
    "  defstruct [:r]",
    "  def area(%Circle{r: r}), do: :math.pi() * r * r",
    "end",
    "IO.puts(\"#{Circle.area(%Circle{r: 2})} text\")",
  ].join('\n') },

  { lang: 'scala', code: [
    "// comment",
    "package geo",
    "case class Circle(r: Double) { def area: Double = Math.PI * r * r }",
    "object Main extends App { println(Circle(2).area) }",
  ].join('\n') },

  { lang: 'clojure', code: [
    ";; comment",
    "(def limit 42)",
    "(defn area [r] (* Math/PI r r))",
    "(println (area 2) :symbol \"text\")",
  ].join('\n') },

  { lang: 'julia', code: [
    "# comment",
    "const LIMIT = 42",
    "function area(r)",
    "  π * r * r",
    "end",
    "println(area(2), \"text\")",
  ].join('\n') },

  { lang: 'r', code: [
    "# comment",
    "limit <- 42L",
    "area <- function(r) pi * r * r",
    "print(area(2))",
    "if (limit > 10) cat(\"text\\n\")",
  ].join('\n') },

  { lang: 'graphql', code: [
    "# comment",
    "type Shape {",
    "  area: Float",
    "  name: String!",
    "}",
    "query { shape { area name } }",
  ].join('\n') },

  { lang: 'proto', code: [
    "// comment",
    "package geo;",
    "message Circle {",
    "  double r = 1;",
    "  string name = 2;",
    "}",
  ].join('\n') },

  { lang: 'hcl', code: [
    "# comment",
    'resource "aws_instance" "web" {',
    '  ami           = "ami-123"',
    "  count         = 2",
    "  tags = { Name = \"maps\" }",
    "}",
  ].join('\n') },

  { lang: 'nix', code: [
    "# comment",
    "{ pkgs }: let limit = 42; in pkgs.writeShellScriptBin \"run\" ''",
    "  echo ${limit}",
    "''",
  ].join('\n') },

  { lang: 'make', code: [
    "# comment",
    "CC = gcc",
    "build: main.c",
    "\t$(CC) -o out main.c",
  ].join('\n') },

  { lang: 'vue', code: [
    "<template>",
    '  <div class="app">{{ message }}</div>',
    "</template>",
    "<script setup>",
    "import { ref } from 'vue'",
    "const message = ref('text')",
    "</script>",
  ].join('\n') },

  { lang: 'svelte', code: [
    "<script>",
    "let count = 42;",
    "</script>",
    '<div class="app">{count}</div>',
  ].join('\n') },

  { lang: 'diff', code: [
    "diff --git a/file.ts b/file.ts",
    "index 1a2b3c..4d5e6f 100644",
    "--- a/file.ts",
    "+++ b/file.ts",
    "@@ -1,3 +1,4 @@",
    " const limit = 42;",
    "-const old = 1;",
    "+const removed = 1;",
    "+const added = 2;",
  ].join('\n') },

  { lang: 'log', code: [
    "2026-11-19T06:12:04Z INFO  worker started port=8080",
    "2026-11-19T06:12:05Z WARN  slow query (412ms)",
    "2026-11-19T06:12:06Z ERROR failed to bind socket",
    "  at process (node:internal/bootstrap) line 42",
  ].join('\n') },

  { lang: 'csv', code: [
    "name,count,note",
    '"maps",12,"quoted, value"',
    '"plain",3,"ok"',
  ].join('\n') },

  { lang: 'http', code: [
    "GET /api/maps HTTP/1.1",
    "Host: example.com",
    "Content-Type: application/json",
    "X-Request-Id: 42",
    "",
    "{ \"ok\": true }",
  ].join('\n') },

  { lang: 'latex', code: [
    "% comment",
    "\\documentclass{article}",
    "\\begin{document}",
    "\\section{Heading}",
    "Text with \\textbf{bold} and $x^2$.",
    "\\end{document}",
  ].join('\n') },
];
