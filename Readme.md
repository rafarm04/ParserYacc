# Analizador Léxico y Sintáctico para el Lenguaje Triton

Este proyecto implementa un **analizador léxico** (`lex.l`) y un **analizador sintáctico** (`parser2.y`) para un subconjunto del lenguaje Triton (basado en Python). Ambos archivos trabajan en conjunto: el lexer convierte el código fuente en tokens y el parser verifica que esa secuencia de tokens respete la gramática del lenguaje.

---

## `lex.l` — Analizador Léxico (Flex)

### ¿Qué hace?

Lee el código fuente Triton carácter por carácter y lo divide en **tokens**: las unidades mínimas con significado (palabras clave, identificadores, números, operadores, etc.). No trabaja solo; es una subrutina que el parser llama mediante `yylex()` cada vez que necesita el siguiente token.

### Componentes principales

**Tablas de símbolos**
Mantiene tres tablas en memoria para guardar los valores de los literales encontrados en el código:
- `identifiers[]` — nombres de variables y funciones (ej: `x`, `softmax_kernel`)
- `numbers[]` — enteros, flotantes y notación científica (ej: `42`, `3.14`, `1e-5`)
- `strings[]` — cadenas de texto sin comillas (ej: `hola mundo`)

Cada tabla evita duplicados: si el mismo identificador aparece varias veces, se guarda una sola vez y se devuelve su número de entrada.

**Sistema de indentación**
Python/Triton usa la indentación para delimitar bloques en lugar de llaves `{}`. El lexer detecta los cambios de nivel y emite tres tokens especiales:
- `NEWLINE` — fin de línea lógica
- `INDENT` — la siguiente línea tiene más indentación (abre un bloque)
- `DEDENT` — la siguiente línea tiene menos indentación (cierra un bloque)

Para manejar múltiples `DEDENT` consecutivos (que ocurren al cerrar varios bloques anidados de una vez), usa una **pila de niveles** (`indent_stack`) y una **cola de tokens pendientes** (`token_queue`).

**Wrapper `yylex()`**
Flex genera internamente una función llamada `internal_yylex()`. El wrapper público `yylex()` revisa primero si hay tokens pendientes en la cola y los devuelve antes de llamar a Flex. Así el parser recibe siempre los tokens en el orden correcto.

### Tokens reconocidos

| Categoría | Ejemplos |
|-----------|---------|
| Palabras reservadas | `def`, `for`, `if`, `else`, `while`, `return`, `class`, ... |
| Identificadores | cualquier nombre que empiece con letra o `_` |
| Literales numéricos | `42` (INT), `3.14` (FLOAT), `1e-5` (SCIENTIFIC) |
| Strings | `"hola"`, `'mundo'` |
| Operadores aritméticos | `+`, `-`, `*`, `/`, `**`, `//`, `%` |
| Operadores de comparación | `==`, `!=`, `<`, `>`, `<=`, `>=` |
| Operadores de bits | `&`, `\|`, `~`, `^`, `<<`, `>>` |
| Delimitadores | `.`, `,`, `:`, `@`, `(`, `)`, `[`, `]`, `{`, `}` |
| Estructura | `NEWLINE`, `INDENT`, `DEDENT` |

### Qué hace con los literales

Cuando reconoce un literal (número, string o identificador), lo agrega a la tabla correspondiente y guarda su número de entrada en `yylval.entry` antes de retornar el token. El parser puede así acceder al valor a través de `$n`.

---

## `parser2.y` — Analizador Sintáctico (Bison/Yacc)

### ¿Qué hace?

Recibe los tokens del lexer y verifica que su secuencia forme un programa Triton válido según la gramática del lenguaje. Usa un parser **LALR(1)** estándar. Si la sintaxis es correcta, termina sin errores; si no, reporta en qué línea y cerca de qué token ocurrió el problema.

### Tipos semánticos

Define una unión con dos campos:

```c
%union {
    int entry;      // entrada en tabla de símbolos (para literales)
    int is_lvalue;  // 1 si la expresión puede ser lado izquierdo de asignación
}
```

El campo `is_lvalue` permite detectar asignaciones inválidas como `42 = x` o `f() = 3` sin necesidad de duplicar reglas en la gramática.

### Estructura de la gramática

```
program
 └── lista_declaraciones
      ├── sentencia_simple NEWLINE
      │    ├── expresiones / asignaciones
      │    ├── imports / returns / deletes / assert / raise
      │    └── break / continue / pass
      └── sentencia_compuesta
           ├── func_def   (def nombre(...): indentacion)
           ├── class_def  (class nombre: indentacion)
           ├── ifs        (if ... elif ... else ...)
           ├── for        (for x in ...: indentacion)
           ├── while      (while ...: indentacion)
           └── trys       (try: ... except: ...)
```

**Bloques indentados** — la regla `indentacion` espera exactamente:
```
NEWLINE INDENT lista_declaraciones DEDENT
```
Esto conecta directamente con los tokens que el lexer emite al detectar cambios de nivel.

**Precedencia de operadores** — declarada de menor a mayor prioridad:
```
OR → AND → NOT → comparaciones → | → ^ → & → << >> → + - → * / // % → menos unario ~ → **
```

**Verificación semántica** — aunque es un parser sintáctico, realiza dos comprobaciones semánticas:
- En asignaciones: verifica que el lado izquierdo sea asignable (variable, atributo o índice).
- En `del`: verifica que el operando sea eliminable.

### Manejo de errores

- `yyerror` — llamado por Bison ante un error sintáctico. Imprime la línea y el token problemático.
- `semantic_error` — llamado desde las acciones de la gramática ante un error semántico.
- Ambos incrementan `error_count`. El `main()` revisa este contador al final para reportar éxito o fallo correctamente, incluso cuando el parser logró recuperarse de un error mediante la regla `error NEWLINE`.

---

## Cómo se conectan

```
archivo.triton
      │
      ▼
   lex.l  (Flex)
   yylex() ──→ retorna token + yylval.entry
      │
      ▼
 parser2.y  (Bison)
 yyparse() llama a yylex() repetidamente
      │
      ├── token válido → avanza en la gramática
      └── token inválido → yyerror(), intenta recuperarse
```

1. `main()` (en `parser2.y`) abre el archivo `.triton` y llama a `yyparse()`.
2. `yyparse()` llama a `yylex()` cada vez que necesita el siguiente token.
3. `yylex()` (en `lex.l`) lee el código fuente, reconoce el patrón y retorna el tipo de token. Para literales, además guarda el valor en `yylval.entry`.
4. Bison usa el token para avanzar en la gramática; si la secuencia es válida, continúa. Si no, llama a `yyerror()`.
5. Al llegar al final del archivo, `yyparse()` retorna y `main()` reporta el resultado.

Los dos archivos comparten el mismo conjunto de constantes de token (`DEF`, `IF`, `IDENTIFIER`, etc.) a través de `y.tab.h`, que Bison genera automáticamente a partir de `parser2.y`. El lexer incluye ese archivo con `#include "y.tab.h"`.

---

## Compilación y uso

### Requisitos

- `flex` (generador de analizadores léxicos)
- `bison` (generador de parsers LALR)
- `gcc` (compilador de C)

### Comandos

```bash
# 1. Generar el parser (produce y.tab.c, y.tab.h y y.output)
bison -d -v parser2.y

# 2. Generar el lexer (produce lex.yy.c)
flex lex.l

# 3. Compilar todo junto
gcc y.tab.c lex.yy.c -o parser -lfl

# 4. Ejecutar con un archivo Triton
./parser archivo.triton
```

El programa imprime en `stderr`:
- Los errores encontrados (línea y token problemático).
- Al final: `Analisis sintactico completado exitosamente.` o `El analisis sintactico fallo con N error(es).`
