/* ============================================================
   ANALIZADOR SINTÁCTICO (PARSER) PARA EL LENGUAJE TRITON
   ============================================================
   Usa el parser LALR(1) ESTÁNDAR de Yacc/Bison (el visto en clase).
   No usa extensiones como GLR.

   Se compila con:
     bison -d -v parser.y         (genera y.tab.c, y.tab.h y y.output)
     flex lexicalAnalyzer.l        (genera lex.yy.c)
     gcc y.tab.c lex.yy.c -o parser -lfl

   Uso:
     ./parser archivo.triton
   ============================================================ */


/* ============================================================
   SECCIÓN 1 — CÓDIGO C Y DEFINICIONES
   ============================================================ */
%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int yylex(void);
extern int yylineno;
extern char *yytext;

void yyerror(const char *s);

/* Contador global de errores detectados durante el análisis.
   Se incrementa en errores sintácticos (yyerror) y semánticos
   (semantic_error). main() lo revisa para reportar éxito o fallo,
   incluso cuando el parser logra RECUPERARSE de un error mediante
   la regla 'error NEWLINE' (que de otro modo haría que yyparse
   devolviera 0 y se reportara éxito por error). */
int error_count = 0;

/* Reporta un error SEMÁNTICO detectado durante el parsing,
   por ejemplo: el lado izquierdo de una asignación no es asignable. */
void semantic_error(const char *s);
%}


/* ============================================================
   UNIÓN DE TIPOS SEMÁNTICOS
   ============================================================
   entry     : entrada en la tabla de símbolos (tokens literales).
   is_lvalue : 1 si una expresión puede ser lado izquierdo de una
               asignación (un nombre, un atributo o un índice);
               0 en cualquier otro caso (literal, llamada, operación...).
   ============================================================ */
%union {
    int entry;
    int is_lvalue;
}


/* ============================================================
   DECLARACIÓN DE TOKENS
   ============================================================ */

/* --- Tokens con valor semántico (tienen entrada en tabla de símbolos) --- */
%token <entry> IDENTIFIER INT FLOAT SCIENTIFIC STRING

/* --- Palabras reservadas --- */
%token DEF FOR IF ELSE ELIF WHILE IMPORT AS IN TRUE FALSE NONE RETURN CLASS
%token BREAK CONTINUE PASS AND OR NOT IS ASSERT FROM TRY EXCEPT
%token GLOBAL RAISE DEL

/* --- Operadores --- */
%token PLUS MINUS DIVIDE MULTIPLY POWER FLOOR_DIV MODULO EQUAL
%token LESS_THAN GREATER_THAN NOT_EQUAL LESS_EQUAL GREATER_EQUAL
%token DOUBLE_EQUAL

/* --- Operadores de bits --- */
%token BIT_AND BIT_OR BIT_NOT BIT_XOR LEFT_SHIFT RIGHT_SHIFT

/* --- Delimitadores --- */
%token DOT COMMA COLON AT_SIGN
%token LPAREN RPAREN LBRACKET RBRACKET LBRACE RBRACE

/* --- Tokens de estructura (indentación) --- */
%token INDENT DEDENT NEWLINE


/* ============================================================
   TIPOS DE LOS NO-TERMINALES
   ============================================================
   Estos tres no-terminales sintetizan el atributo 'is_lvalue'
   para poder verificar, de forma semántica, si el lado izquierdo
   de una asignación es realmente asignable.
   ============================================================ */
%type <is_lvalue> expresiones caso_base atomo


/* ============================================================
   PRECEDENCIA Y ASOCIATIVIDAD DE OPERADORES
   ============================================================
   De MENOR a MAYOR prioridad. En Python: OR < AND < NOT.
   %left  izquierda-derecha | %right derecha-izquierda
   %nonassoc no encadenable (a < b < c es error)
   ============================================================ */
%left OR
%left AND
%right NOT
%nonassoc LESS_THAN GREATER_THAN LESS_EQUAL GREATER_EQUAL DOUBLE_EQUAL NOT_EQUAL IS IN
%left BIT_OR
%left BIT_XOR
%left BIT_AND
%left LEFT_SHIFT RIGHT_SHIFT
%left PLUS MINUS
%left MULTIPLY DIVIDE FLOOR_DIV MODULO
%right UMINUS BIT_NOT
%right POWER


/* ============================================================
   SÍMBOLO INICIAL
   ============================================================
   Parser LALR(1) estándar. Tres decisiones evitan conflictos
   reduce/reduce (explicadas en cada regla):
     1. El lado izquierdo de una asignación es 'expresiones'; la
        validez del l-value se verifica de forma SEMÁNTICA.
     2. El objetivo del 'for' es un no-terminal restringido a
        identificadores ('objetivo_for'), para no chocar con IN.
     3. Se omiten 'is not' y 'not in' (chocan con el NOT unario).
   ============================================================ */
%start program


%%

program
    : lista_declaraciones
    ;

lista_declaraciones
    : declaracion
    | lista_declaraciones declaracion
    ;

declaracion
    : sentencia_simple NEWLINE
    | sentencia_compuesta
    | NEWLINE
    | error NEWLINE              { yyerrok; }
    ;

sentencia_simple
    : BREAK
    | CONTINUE
    | PASS
    | expresiones
    | asignaciones
    | declaraciones_globales
    | imports
    | returns
    | deletes
    | assert
    | raise
    ;

sentencia_compuesta
    : class_def
    | func_def
    | ifs
    | for
    | while
    | trys
    ;

/* Expresiones. La precedencia la dan las declaraciones de arriba.
   Cada operador produce un resultado que NO es asignable ($$ = 0);
   solo 'caso_base' puede serlo (hereda el flag con $$ = $1). */
expresiones
    : expresiones OR expresiones              { $$ = 0; }
    | expresiones AND expresiones             { $$ = 0; }
    | NOT expresiones                         { $$ = 0; }
    | expresiones LESS_THAN expresiones       { $$ = 0; }
    | expresiones GREATER_THAN expresiones    { $$ = 0; }
    | expresiones DOUBLE_EQUAL expresiones    { $$ = 0; }
    | expresiones NOT_EQUAL expresiones       { $$ = 0; }
    | expresiones LESS_EQUAL expresiones      { $$ = 0; }
    | expresiones GREATER_EQUAL expresiones   { $$ = 0; }
    | expresiones IS expresiones              { $$ = 0; }
    | expresiones IN expresiones              { $$ = 0; }
    | expresiones BIT_OR expresiones          { $$ = 0; }
    | expresiones BIT_XOR expresiones         { $$ = 0; }
    | expresiones BIT_AND expresiones         { $$ = 0; }
    | expresiones LEFT_SHIFT expresiones      { $$ = 0; }
    | expresiones RIGHT_SHIFT expresiones     { $$ = 0; }
    | expresiones PLUS expresiones            { $$ = 0; }
    | expresiones MINUS expresiones           { $$ = 0; }
    | expresiones MULTIPLY expresiones        { $$ = 0; }
    | expresiones DIVIDE expresiones          { $$ = 0; }
    | expresiones FLOOR_DIV expresiones       { $$ = 0; }
    | expresiones MODULO expresiones          { $$ = 0; }
    | expresiones POWER expresiones           { $$ = 0; }
    | MINUS expresiones %prec UMINUS          { $$ = 0; }
    | PLUS expresiones %prec UMINUS           { $$ = 0; }
    | BIT_NOT expresiones %prec UMINUS        { $$ = 0; }
    | caso_base                               { $$ = $1; }
    ;

/* Casos base extendidos (recursivos por la izquierda).
   Una llamada f() NO es asignable; un índice a[i] y un atributo
   o.x SÍ lo son. */
caso_base
    : caso_base LPAREN lista_argumentos RPAREN   { $$ = 0; }
    | caso_base LBRACKET expresiones RBRACKET    { $$ = 1; }
    | caso_base DOT IDENTIFIER                    { $$ = 1; }
    | atomo                                       { $$ = $1; }
    ;

lista_argumentos
    : /* vacío (epsilon) */
    | sublista_argumentos
    ;

sublista_argumentos
    : argumento
    | sublista_argumentos COMMA argumento
    ;

argumento
    : expresiones
    | IDENTIFIER EQUAL expresiones
    | IDENTIFIER COLON expresiones
    | IDENTIFIER COLON expresiones EQUAL expresiones
    | MULTIPLY expresiones
    | POWER expresiones
    ;

/* Átomos. Solo un IDENTIFIER (un nombre) es asignable por sí mismo. */
atomo
    : IDENTIFIER                          { $$ = 1; }
    | INT                                 { $$ = 0; }
    | FLOAT                               { $$ = 0; }
    | SCIENTIFIC                          { $$ = 0; }
    | STRING                              { $$ = 0; }
    | TRUE                                { $$ = 0; }
    | FALSE                               { $$ = 0; }
    | NONE                                { $$ = 0; }
    | LPAREN lista_argumentos RPAREN      { $$ = 0; }
    | LBRACKET lista_argumentos RBRACKET  { $$ = 0; }
    | LBRACE lista_diccionario RBRACE     { $$ = 0; }
    ;

lista_diccionario
    : /* vacío (epsilon) */
    | sublista_diccionario
    ;

sublista_diccionario
    : atomo COLON atomo
    | sublista_diccionario COMMA atomo COLON atomo
    ;

/* Asignaciones. El lado izquierdo es 'expresiones' (ver SÍMBOLO
   INICIAL, decisión 1). La validez del l-value se valida aquí, de
   forma semántica: si la expresión izquierda no es asignable
   (is_lvalue == 0), se reporta un error semántico. */
asignaciones
    : expresiones EQUAL expresiones
        { if (!$1) semantic_error("el lado izquierdo de la asignacion no es asignable"); }
    | expresiones COLON nombre_punto EQUAL expresiones
        { if (!$1) semantic_error("el lado izquierdo de la asignacion no es asignable"); }
    | expresiones COLON nombre_punto
        { if (!$1) semantic_error("el lado izquierdo de la anotacion no es asignable"); }
    ;

nombre_punto
    : IDENTIFIER
    | nombre_punto DOT IDENTIFIER
    ;

declaraciones_globales
    : GLOBAL lista_identificadores
    ;

lista_identificadores
    : IDENTIFIER
    | lista_identificadores COMMA IDENTIFIER
    ;

imports
    : IMPORT nombre_punto
    | IMPORT nombre_punto AS IDENTIFIER
    | FROM nombre_punto IMPORT lista_importacion
    | FROM nombre_punto IMPORT MULTIPLY
    ;

lista_importacion
    : IDENTIFIER
    | IDENTIFIER AS IDENTIFIER
    | lista_importacion COMMA IDENTIFIER
    | lista_importacion COMMA IDENTIFIER AS IDENTIFIER
    ;

returns
    : RETURN
    | RETURN expresiones
    ;

/* Igual que en las asignaciones, el operando se valida semánticamente. */
deletes
    : DEL expresiones
        { if (!$2) semantic_error("el operando de 'del' no es eliminable"); }
    ;

assert
    : ASSERT expresiones
    ;

raise
    : RAISE
    | RAISE expresiones
    ;

/* ----------------------------------------------------------
   Definiciones de clase.
   Permite clases simples y clases con argumentos/herencias
   entre paréntesis.
   ---------------------------------------------------------- */
class_def
    : CLASS IDENTIFIER COLON indentacion
    | CLASS IDENTIFIER LPAREN lista_argumentos RPAREN COLON indentacion
    ;

/* El operador '->' se forma con MINUS GREATER_THAN (tokens existentes). */
func_def
    : lista_decoradores DEF IDENTIFIER LPAREN lista_argumentos RPAREN COLON indentacion
    | lista_decoradores DEF IDENTIFIER LPAREN lista_argumentos RPAREN MINUS GREATER_THAN nombre_punto COLON indentacion
    ;

lista_decoradores
    : /* vacío (epsilon) */
    | lista_decoradores AT_SIGN nombre_punto NEWLINE
    | lista_decoradores AT_SIGN nombre_punto LPAREN lista_argumentos RPAREN NEWLINE
    ;

indentacion
    : NEWLINE INDENT lista_declaraciones DEDENT
    ;

ifs
    : IF expresiones COLON indentacion elif else
    ;

elif
    : /* vacío (epsilon) */
    | elif ELIF expresiones COLON indentacion
    ;

else
    : /* vacío (epsilon) */
    | ELSE COLON indentacion
    ;

/* El objetivo del for es 'objetivo_for' (solo identificadores),
   no 'expresiones', para no chocar con el operador IN. */
for
    : FOR objetivo_for IN expresiones COLON indentacion else
    ;

objetivo_for
    : IDENTIFIER
    | objetivo_for COMMA IDENTIFIER
    ;

while
    : WHILE expresiones COLON indentacion else
    ;

trys
    : TRY COLON indentacion except else
    ;

except
    : except_tipados
    | except_tipados EXCEPT COLON indentacion
    | EXCEPT COLON indentacion
    ;

except_tipados
    : EXCEPT expresiones COLON indentacion
    | EXCEPT expresiones AS IDENTIFIER COLON indentacion
    | except_tipados EXCEPT expresiones COLON indentacion
    | except_tipados EXCEPT expresiones AS IDENTIFIER COLON indentacion
    ;


%%
/* ============================================================
   SECCIÓN 3 — CÓDIGO C DEL USUARIO
   ============================================================ */

/* Manejo de errores SINTÁCTICOS (lo llama Bison automáticamente). */
void yyerror(const char *s) {
    error_count++;
    fprintf(stderr,
        "Error sintactico linea %d cerca de '%s': %s\n",
        yylineno, yytext, s);
}

/* Manejo de errores SEMÁNTICOS (lo llamamos nosotros desde las acciones). */
void semantic_error(const char *s) {
    error_count++;
    fprintf(stderr, "Error semantico linea %d: %s\n", yylineno, s);
}

int main(int argc, char *argv[]) {
    if (argc > 1) {
        if (freopen(argv[1], "r", stdin) == NULL) {
            fprintf(stderr, "Error: no se pudo abrir el archivo: %s\n", argv[1]);
            return 1;
        }
    }

    int resultado = yyparse();

    /* El parser puede RECUPERARSE de errores y devolver 0; por eso no
       basta con revisar 'resultado': revisamos también 'error_count'
       para no reportar exito si hubo cualquier error. */
    if (resultado == 0 && error_count == 0) {
        fprintf(stderr, "Analisis sintactico completado exitosamente.\n");
        return 0;
    } else {
        fprintf(stderr, "El analisis sintactico fallo con %d error(es).\n", error_count);
        return 1;
    }
}
