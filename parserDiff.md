# Diferencias entre `parser.y` y `parser2.y`

---

## 1. Tipo de parser: GLR vs LALR(1)

**`parser.y`** — usa el modo GLR (Generalized LR):
```
%glr-parser
%expect 0
%expect-rr 15
%start program
```

**`parser2.y`** — usa el parser LALR(1) estándar:
```
%start program
```

`%glr-parser` le permite a Bison explorar múltiples derivaciones en paralelo cuando hay ambigüedad. Se necesitaban porque `parser.y` tiene conflictos reduce/reduce en varios puntos (de ahí `%expect-rr 15`). `parser2.y` elimina esos conflictos reestructurando la gramática y por eso no necesita GLR.

---

## 2. Unión de tipos semánticos (`%union`)

**`parser.y`:**
```c
%union {
    int entry;
}
```

**`parser2.y`:**
```c
%union {
    int entry;
    int is_lvalue;
}
```

`parser2.y` agrega el campo `is_lvalue` para verificar semánticamente si una expresión puede ser el lado izquierdo de una asignación (`= 1` si es asignable, `= 0` si no). Esto permite unificar `expresiones` y `objetivo_asignacion` en un solo no-terminal sin crear conflictos gramaticales.

---

## 3. Declaración `%type` para `is_lvalue`

**`parser.y`:** ninguna declaración `%type`.

**`parser2.y`:**
```
%type <is_lvalue> expresiones caso_base atomo
```

Necesaria para que Bison sepa que `expresiones`, `caso_base` y `atomo` sintetizan el atributo `is_lvalue` y no `entry`.

---

## 4. Posición del token `CLASS` en los `%token`

**`parser.y`:**
```
%token DEF FOR IF ELSE ELIF WHILE IMPORT AS IN TRUE FALSE NONE RETURN
%token BREAK CONTINUE PASS AND OR NOT IS ASSERT FROM TRY EXCEPT
%token GLOBAL RAISE DEL CLASS
```

**`parser2.y`:**
```
%token DEF FOR IF ELSE ELIF WHILE IMPORT AS IN TRUE FALSE NONE RETURN CLASS
%token BREAK CONTINUE PASS AND OR NOT IS ASSERT FROM TRY EXCEPT
%token GLOBAL RAISE DEL
```

`CLASS` se mueve al final de la primera línea junto con `RETURN`. Diferencia cosmética sin efecto funcional.

---

## 5. Regla `expresiones`: operadores `IS NOT` y `NOT IN`

**`parser.y`** — incluye estas dos alternativas:
```
| expresiones IS NOT expresiones
| expresiones NOT IN expresiones
```

**`parser2.y`** — las **elimina**:
```
/* IS NOT y NOT IN no están */
```

En LALR(1), `NOT` es también un operador unario prefix. Cuando el parser ve `expresiones IS NOT`, no puede decidir con un solo token de lookahead si `NOT` pertenece a `IS NOT` (operador compuesto) o si comienza una nueva expresión `NOT expresiones`. Esto genera un conflicto shift/reduce irresoluble en modo LALR. Como `parser2.y` no usa GLR, estas dos reglas se eliminan.

---

## 6. Acciones semánticas en `expresiones`, `caso_base` y `atomo`

**`parser.y`** — ninguna acción semántica en estas reglas:
```
expresiones
    : expresiones OR expresiones
    | expresiones AND expresiones
    ...
    | caso_base
    ;
```

**`parser2.y`** — todas las reglas propagan `is_lvalue`:
```c
expresiones
    : expresiones OR expresiones         { $$ = 0; }
    | expresiones AND expresiones        { $$ = 0; }
    ...
    | caso_base                          { $$ = $1; }  /* hereda el flag */
    ;

caso_base
    : caso_base LPAREN lista_argumentos RPAREN  { $$ = 0; }  /* llamada: NO asignable */
    | caso_base LBRACKET expresiones RBRACKET   { $$ = 1; }  /* índice: SÍ asignable */
    | caso_base DOT IDENTIFIER                   { $$ = 1; }  /* atributo: SÍ asignable */
    | atomo                                      { $$ = $1; }
    ;

atomo
    : IDENTIFIER    { $$ = 1; }  /* nombre: SÍ asignable */
    | INT           { $$ = 0; }
    | FLOAT         { $$ = 0; }
    ...
    ;
```

La lógica es: cualquier operación aritmética, lógica o de comparación produce un resultado no-asignable (`$$ = 0`). Solo un nombre, un acceso por índice o un acceso por atributo son asignables (`$$ = 1`).

---

## 7. Regla `asignaciones`: `objetivo_asignacion` vs `expresiones` con chequeo semántico

**`parser.y`** — usa un no-terminal dedicado `objetivo_asignacion`:
```
asignaciones
    : objetivo_asignacion EQUAL expresiones
    | objetivo_asignacion COLON nombre_punto EQUAL expresiones
    | objetivo_asignacion COLON nombre_punto
    ;

objetivo_asignacion
    : IDENTIFIER
    | caso_base DOT IDENTIFIER
    | caso_base LBRACKET expresiones RBRACKET
    ;
```

**`parser2.y`** — usa `expresiones` como lado izquierdo y valida semánticamente:
```c
asignaciones
    : expresiones EQUAL expresiones
        { if (!$1) semantic_error("el lado izquierdo de la asignacion no es asignable"); }
    | expresiones COLON nombre_punto EQUAL expresiones
        { if (!$1) semantic_error("el lado izquierdo de la asignacion no es asignable"); }
    | expresiones COLON nombre_punto
        { if (!$1) semantic_error("el lado izquierdo de la anotacion no es asignable"); }
    ;
```

Este es el cambio estructural más importante de la gramática. En `parser.y`, `objetivo_asignacion` y `expresiones` son no-terminales distintos que ambos pueden comenzar con `IDENTIFIER`, lo que genera conflictos reduce/reduce en modo LALR(1): el parser no sabe si reducir `IDENTIFIER` a `objetivo_asignacion` o dejarlo como inicio de `expresiones`. El modo GLR lo resolvía explorando ambas ramas. `parser2.y` elimina `objetivo_asignacion` por completo: el lado izquierdo de una asignación es cualquier `expresiones`, y si al evaluarla `is_lvalue == 0`, se reporta un error semántico en lugar de uno sintáctico.

---

## 8. No-terminal `objetivo_asignacion` eliminado

**`parser.y`** — existe:
```
objetivo_asignacion
    : IDENTIFIER
    | caso_base DOT IDENTIFIER
    | caso_base LBRACKET expresiones RBRACKET
    ;
```

**`parser2.y`** — no existe. Sus tres formas ahora están cubiertas por `expresiones` + el flag `is_lvalue`.

---

## 9. Regla `deletes`: `objetivo_asignacion` vs `expresiones` con chequeo semántico

**`parser.y`:**
```
deletes
    : DEL objetivo_asignacion
    ;
```

**`parser2.y`:**
```c
deletes
    : DEL expresiones
        { if (!$2) semantic_error("el operando de 'del' no es eliminable"); }
    ;
```

Mismo patrón que en `asignaciones`: se reemplaza el no-terminal restrictivo por `expresiones` y se valida el `is_lvalue` en la acción semántica.

---

## 10. Regla `for`: `objetivo_asignacion` vs `objetivo_for`

**`parser.y`:**
```
for
    : FOR objetivo_asignacion IN expresiones COLON indentacion else
    ;
```

**`parser2.y`:**
```
for
    : FOR objetivo_for IN expresiones COLON indentacion else
    ;

objetivo_for
    : IDENTIFIER
    | objetivo_for COMMA IDENTIFIER
    ;
```

`parser.y` reutilizaba `objetivo_asignacion` como variable de iteración del `for`. En `parser2.y`, al eliminar `objetivo_asignacion`, se crea `objetivo_for` que solo acepta identificadores (simples o en tupla separada por comas). Esto también evita el conflicto con el operador `IN`: si el objetivo del `for` fuera `expresiones`, el parser no podría distinguir `FOR x IN ...` (el `IN` es parte del `for`) de `FOR x IN y ...` (el `IN` es el operador de pertenencia dentro de una expresión). Restringir a solo identificadores elimina esa ambigüedad.

---

## 11. Variables y funciones de manejo de errores

**`parser.y`** — solo `yyerror`:
```c
// No hay error_count ni semantic_error

void yyerror(const char *s) {
    fprintf(stderr,
        "Error sintáctico línea %d cerca de '%s': %s\n",
        yylineno, yytext, s);
}
```

**`parser2.y`** — agrega `error_count` y `semantic_error`:
```c
int error_count = 0;

void semantic_error(const char *s) {
    error_count++;
    fprintf(stderr, "Error semantico linea %d: %s\n", yylineno, s);
}

void yyerror(const char *s) {
    error_count++;
    fprintf(stderr,
        "Error sintactico linea %d cerca de '%s': %s\n",
        yylineno, yytext, s);
}
```

`error_count` es necesario porque el parser puede **recuperarse** de errores sintácticos mediante la regla `error NEWLINE` (que llama `yyerrok` y continúa). En ese caso `yyparse()` devuelve `0` aunque haya habido errores. Sin `error_count`, el `main()` reportaría éxito falsamente.

---

## 12. Función `main`: condición de éxito

**`parser.y`** — solo revisa el valor de retorno de `yyparse()`:
```c
int resultado = yyparse();
if (resultado == 0) {
    fprintf(stderr, "Análisis sintáctico completado exitosamente.\n");
} else {
    fprintf(stderr, "El análisis sintáctico falló con errores.\n");
}
return resultado;
```

**`parser2.y`** — revisa también `error_count`:
```c
int resultado = yyparse();
if (resultado == 0 && error_count == 0) {
    fprintf(stderr, "Analisis sintactico completado exitosamente.\n");
    return 0;
} else {
    fprintf(stderr, "El analisis sintactico fallo con %d error(es).\n", error_count);
    return 1;
}
```

La diferencia es que `parser2.y` reporta el número exacto de errores encontrados (tanto sintácticos como semánticos) y no reporta éxito si `yyparse()` se recuperó de errores pero `error_count > 0`.

---

## Resumen detallado de los cambios

### Problema raíz que motivó los cambios

`parser.y` tiene **15 conflictos reduce/reduce** en modo LALR(1). El origen es que varios no-terminales (`objetivo_asignacion`, `expresiones`) pueden comenzar con el mismo token (`IDENTIFIER`) y el parser no puede decidir cuál aplicar mirando solo un token hacia adelante. La solución en `parser.y` era usar `%glr-parser`, que explora ambas posibilidades en paralelo y descarta la inválida. `parser2.y` reestructura la gramática para que esos conflictos no existan y pueda usar el parser LALR(1) estándar.

### Cambios estructurales en la gramática

| Aspecto | `parser.y` | `parser2.y` | Motivo |
|---------|-----------|-------------|--------|
| Modo de parser | GLR (`%glr-parser`, 15 conflictos rr) | LALR(1) estándar | Eliminar ambigüedades reorganizando la gramática |
| Lado izquierdo de asignación | No-terminal `objetivo_asignacion` | `expresiones` + chequeo semántico `is_lvalue` | Evitar conflicto reduce/reduce con `expresiones` |
| Operando de `del` | `objetivo_asignacion` | `expresiones` + chequeo semántico `is_lvalue` | Mismo motivo que asignaciones |
| Variable de iteración `for` | `objetivo_asignacion` | No-terminal nuevo `objetivo_for` (solo `IDENTIFIER`) | Evitar conflicto con el operador `IN` |
| `IS NOT` y `NOT IN` | Presentes como alternativas en `expresiones` | Eliminados | Conflicto shift/reduce con `NOT` unario en LALR(1) |
| No-terminal `objetivo_asignacion` | Existe | Eliminado | Reemplazado por `is_lvalue` en `expresiones` |

### Cambios en el sistema de tipos semánticos

| Aspecto | `parser.y` | `parser2.y` |
|---------|-----------|-------------|
| Campos en `%union` | Solo `entry` | `entry` + `is_lvalue` |
| `%type` para no-terminales | Ninguno | `expresiones`, `caso_base`, `atomo` tipados con `is_lvalue` |
| Acciones semánticas en `expresiones` | Ninguna | `$$ = 0` (operaciones) o `$$ = $1` (propagación) |
| Acciones semánticas en `caso_base` | Ninguna | `$$ = 1` (índice, atributo), `$$ = 0` (llamada) |
| Acciones semánticas en `atomo` | Ninguna | `$$ = 1` (IDENTIFIER), `$$ = 0` (literales) |

### Cambios en el manejo de errores

| Aspecto | `parser.y` | `parser2.y` |
|---------|-----------|-------------|
| Contador de errores | No existe | `error_count` global |
| Errores semánticos | No existe `semantic_error` | `semantic_error()` incrementa `error_count` |
| `yyerror` incrementa contador | No | Sí |
| Condición de éxito en `main()` | `yyparse() == 0` | `yyparse() == 0 && error_count == 0` |
| Mensaje de fallo | Genérico | Muestra el número exacto de errores |
