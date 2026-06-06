# Diferencias entre `lexicalAnalyzer_comentado.l` y `lex.l`

## Resumen general

`lexicalAnalyzer_comentado.l` es una versión que **produce JSON** de forma autónoma (lexer standalone). `lex.l` es la versión **integrada con el parser** (Bison/yacc): ya no genera JSON ni lleva lista de tokens, solo retorna tokens al parser.

---

## 1. Descripción en el encabezado (SALIDA)

| `lexicalAnalyzer_comentado.l` | `lex.l` |
|-------------------------------|---------|
| Produce un archivo JSON con `token_ids`, `symbol_tables` y `tokens` | Ya **no produce JSON**. Funciona como subrutina del parser: cada llamada a `yylex()` retorna el siguiente token y guarda literales en `yylval.entry` |

---

## 2. Estructura `TokenEntry` y lista de tokens

**Solo en `lexicalAnalyzer_comentado.l` (líneas 117–134):**
```c
typedef struct {
    int token_id;
    int symbol_table_entry;
} TokenEntry;

static TokenEntry token_list[MAX_ENTRIES * 8];
static int token_count = 0;
```
`lex.l` no tiene esta estructura — no necesita guardar la lista porque el parser consume los tokens en tiempo real.

---

## 3. Enum `TokenId`

**Solo en `lexicalAnalyzer_comentado.l` (líneas 199–288):**
```c
enum TokenId {
    TOK_DEF = 1, TOK_FOR = 2, ... TOK_DEDENT = 66
};
```
`lex.l` no define este enum — las constantes de token provienen de `y.tab.h` generado por Bison.

---

## 4. Funciones presentes en cada archivo

| Función | `lexicalAnalyzer_comentado.l` | `lex.l` |
|---------|-------------------------------|---------|
| `print_json_string` | ✅ (líneas 314–344) | ❌ |
| `token_id_from_name` | ✅ (líneas 360–449) | ❌ |
| `add_identifier` | ✅ | ✅ |
| `add_number` | ✅ | ✅ |
| `add_string` | ✅ | ✅ |
| `add_token` | ✅ (líneas 592–614) | ❌ |
| `print_results` | ✅ (líneas 629–704) | ❌ |

---

## 5. Reglas de palabras reservadas (keywords)

**`lexicalAnalyzer_comentado.l`** — llama a `add_token` Y retorna el token:
```c
"def"  { add_token("DEF", 0); return DEF; }
"for"  { add_token("FOR", 0); return FOR; }
...
"class" { add_token("CLASS", 0); return CLASS; }   // incluye "class"
```

**`lex.l`** — solo retorna el token (sin `add_token`):
```c
"def"  { return DEF; }
"for"  { return FOR; }
...
// NO tiene regla para "class"
```

> **Diferencia adicional:** `lexicalAnalyzer_comentado.l` incluye la keyword `"class"` (línea 966). `lex.l` **no tiene** esta regla.

---

## 6. Reglas de operadores y delimitadores

**`lexicalAnalyzer_comentado.l`** — llama a `add_token` antes de retornar:
```c
"**"  { add_token("POWER", 0); return POWER; }
"+"   { add_token("PLUS",  0); return PLUS;  }
"."   { add_token("DOT",   0); return DOT;   }
```

**`lex.l`** — solo retorna:
```c
"**"  { return POWER; }
"+"   { return PLUS;  }
"."   { return DOT;   }
```

---

## 7. Reglas de literales

**`lexicalAnalyzer_comentado.l`** — guarda en `yylval.entry` Y llama a `add_token`:
```c
{STR_DQ} { yylval.entry = add_string(yytext);
            add_token("STRING", yylval.entry); return STRING; }
{INT}    { yylval.entry = add_number(yytext, "int");
            add_token("INT", yylval.entry);    return INT;    }
{ID}     { yylval.entry = add_identifier(yytext);
            add_token("IDENTIFIER", yylval.entry); return IDENTIFIER; }
```

**`lex.l`** — guarda en `yylval.entry` y retorna (sin `add_token`):
```c
{STR_DQ} { yylval.entry = add_string(yytext);    return STRING;     }
{INT}    { yylval.entry = add_number(yytext, "int"); return INT;     }
{ID}     { yylval.entry = add_identifier(yytext); return IDENTIFIER; }
```

---

## 8. Regla de salto de línea / indentación (`\n`)

**`lexicalAnalyzer_comentado.l`** — registra NEWLINE, INDENT y DEDENT en la lista JSON:
```c
add_token("NEWLINE", 0);
...
add_token("INDENT", 0);   // al aumentar indentación
...
add_token("DEDENT", 0);   // al disminuir indentación
```

**`lex.l`** — elimina todas las llamadas a `add_token`; solo encola y retorna tokens al parser.

---

## 9. Regla de fin de archivo (`<<EOF>>`)

**`lexicalAnalyzer_comentado.l`:**
```c
add_token("NEWLINE", 0);
while (indent_top > 0) {
    indent_top--;
    add_token("DEDENT", 0);   // registra DEDENTs en lista JSON
    enqueue_token(DEDENT);
}
```

**`lex.l`:**
```c
// sin add_token("NEWLINE", 0)
while (indent_top > 0) {
    indent_top--;
    // sin add_token("DEDENT", 0)
    enqueue_token(DEDENT);
}
```

---

## 10. Sección 3 — `main()`

| `lexicalAnalyzer_comentado.l` | `lex.l` |
|-------------------------------|---------|
| Tiene un `main()` **comentado** (líneas 1119–1176) que abre archivos, llama a `yylex()` y luego a `print_results()` | **No tiene `main()`** — el punto de entrada lo provee el parser (Bison) |

---

## Tabla resumen

| Característica | `lexicalAnalyzer_comentado.l` | `lex.l` |
|----------------|-------------------------------|---------|
| Produce JSON | ✅ | ❌ |
| Lista de tokens (`token_list`) | ✅ | ❌ |
| Enum `TokenId` | ✅ | ❌ |
| `add_token()` en cada regla | ✅ | ❌ |
| `print_results()` | ✅ | ❌ |
| Keyword `"class"` | ✅ | ❌ |
| Integrado con Bison (usa `y.tab.h` directamente) | ✅ | ✅ |
| Guarda literales en `yylval.entry` | ✅ | ✅ |
| Sistema de indentación (INDENT/DEDENT) | ✅ | ✅ |
| `main()` | comentado | ausente |
