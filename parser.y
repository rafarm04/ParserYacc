/* ============================================================
   ANALIZADOR SINTÁCTICO (PARSER) PARA EL LENGUAJE TRITON
   ============================================================
   Este archivo define la gramática del lenguaje usando Yacc/Bison.
   Trabaja en conjunto con el analizador léxico (lexicalAnalyzer.l)
   para verificar que la estructura del código fuente sea válida.

   Se compila con:
     bison -d -y parser.y        (genera y.tab.c y y.tab.h)
     flex lexicalAnalyzer.l       (genera lex.yy.c)
     gcc y.tab.c lex.yy.c -o parser -lfl

   Uso:
     ./parser < archivo.triton
   ============================================================ */


/* ============================================================
   SECCIÓN 1 — CÓDIGO C Y DEFINICIONES
   ============================================================ */
%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* yylex() es la función generada por Flex que obtiene el siguiente token */
extern int yylex(void);

/* yylineno lleva la cuenta del número de línea actual (viene de Flex) */
extern int yylineno;

/* yytext apunta al texto del token actual reconocido por Flex */
extern char *yytext;

/* Función de manejo de errores sintácticos */
void yyerror(const char *s);
%}


/* ============================================================
   UNIÓN DE TIPOS SEMÁNTICOS
   ============================================================
   Define los posibles tipos de valor que un token o no-terminal
   puede tener. Aquí usamos "entry" para tokens que tienen
   entrada en la tabla de símbolos (identificadores, números, strings).
   ============================================================ */
%union {
    int entry;
}


/* ============================================================
   DECLARACIÓN DE TOKENS
   ============================================================ */

/* --- Tokens con valor semántico (tienen entrada en tabla de símbolos) --- */
%token <entry> IDENTIFIER INT FLOAT SCIENTIFIC STRING

/* --- Palabras reservadas --- */
%token DEF FOR IF ELSE ELIF WHILE IMPORT AS IN TRUE FALSE NONE RETURN
%token BREAK CONTINUE PASS AND OR NOT IS ASSERT FROM TRY EXCEPT
%token GLOBAL RAISE DEL CLASS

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
   PRECEDENCIA Y ASOCIATIVIDAD DE OPERADORES
   ============================================================
   Las reglas se listan de MENOR a MAYOR prioridad.
   Operadores en la misma línea %left/%right tienen la misma prioridad.

   %left      → asocia de izquierda a derecha (a + b + c = (a+b) + c)
   %right     → asocia de derecha a izquierda (a**b**c = a ** (b**c))
   %nonassoc  → no se permite encadenar (a < b < c es un error)
   ============================================================ */

/* CAMBIO: Se agregan los operadores lógicos OR, AND y NOT que faltaban
   en las declaraciones de precedencia originales.
   En Python: OR < AND < NOT (NOT tiene la mayor prioridad de los tres).
   Sin estas declaraciones, expresiones como "a and b or not z"
   son ambiguas porque el parser no sabe cómo agruparlas. */

/* Operadores lógicos (menor prioridad de todos) */
%left OR
%left AND
%right NOT

/* Operadores de comparación y pertenencia */
%nonassoc LESS_THAN GREATER_THAN LESS_EQUAL GREATER_EQUAL DOUBLE_EQUAL NOT_EQUAL IS IN

/* Operadores de bits lógicos */
%left BIT_OR
%left BIT_XOR
%left BIT_AND

/* Desplazamiento de bits */
%left LEFT_SHIFT RIGHT_SHIFT

/* Suma y Resta */
%left PLUS MINUS

/* Multiplicación, División, División entera y Módulo */
%left MULTIPLY DIVIDE FLOOR_DIV MODULO

/* Operadores unarios y complemento de bits */
%right UMINUS BIT_NOT

/* Exponenciación (Mayor prioridad, asocia de derecha a izquierda) */
%right POWER


/* ============================================================
   SÍMBOLO INICIAL
   ============================================================
   %glr-parser permite que Bison maneje ambigüedades gramaticales.
   Esto es necesario porque IDENTIFIER puede reducirse tanto a
   "objetivo_asignacion" como a "atomo" (inicio de "expresiones"),
   y con LALR(1) el parser no puede distinguirlas con 1 solo
   token de lookahead (ej: FOR IDENTIFIER IN... ¿es for-loop o
   expresión con operador IN?).

   GLR explora ambas posibilidades en paralelo y descarta la
   que no funcione.
   ============================================================ */
%glr-parser
%expect 0
%expect-rr 15
%start program


/* ============================================================
   SECCIÓN 2 — REGLAS GRAMATICALES
   ============================================================
   Formato BNF de cada producción:
     no_terminal : alternativa1   { acción C }
                 | alternativa2   { acción C }
                 ;
   ============================================================ */
%%

/* ----------------------------------------------------------
   Punto de inicio del parser.
   Representa un programa completo formado por una o más
   declaraciones.
   ---------------------------------------------------------- */
program
    : lista_declaraciones
    ;

/* ----------------------------------------------------------
   Lista principal de instrucciones del programa.
   Permite que el programa tenga una sola declaración o
   varias declaraciones seguidas.
   ---------------------------------------------------------- */
lista_declaraciones
    : declaracion
    | lista_declaraciones declaracion
    ;

/* ----------------------------------------------------------
   Una declaración puede ser:
   - Una sentencia simple terminada en NEWLINE
   - Una sentencia compuesta (if, while, for, función, clase)
   - Una línea vacía (solo NEWLINE)
   - Un caso de error sintáctico (recuperación de errores)
   ---------------------------------------------------------- */
declaracion
    : sentencia_simple NEWLINE
    | sentencia_compuesta
    | NEWLINE
    | error NEWLINE              { yyerrok; }
    ;

/* ----------------------------------------------------------
   Sentencias que ocupan una sola línea.
   Incluye instrucciones de control, expresiones, asignaciones,
   import, returns, delete, assert y raise.
   ---------------------------------------------------------- */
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

/* ----------------------------------------------------------
   Sentencias compuestas.
   Son estructuras que normalmente tienen bloque interno
   con indentación.
   ---------------------------------------------------------- */
sentencia_compuesta
    : class_def
    | func_def
    | ifs
    | for
    | while
    | trys
    ;

/* ----------------------------------------------------------
   Expresiones del lenguaje.
   Incluye operadores lógicos, comparaciones, operadores
   bit a bit, operaciones aritméticas, potencia y unarios.
   ---------------------------------------------------------- */
expresiones
    : expresiones OR expresiones
    | expresiones AND expresiones
    | NOT expresiones
    | expresiones LESS_THAN expresiones
    | expresiones GREATER_THAN expresiones
    | expresiones DOUBLE_EQUAL expresiones
    | expresiones NOT_EQUAL expresiones
    | expresiones LESS_EQUAL expresiones
    | expresiones GREATER_EQUAL expresiones
    | expresiones IS expresiones
    | expresiones IS NOT expresiones 
    | expresiones IN expresiones
    | expresiones NOT IN expresiones
    | expresiones BIT_OR expresiones
    | expresiones BIT_XOR expresiones
    | expresiones BIT_AND expresiones
    | expresiones LEFT_SHIFT expresiones
    | expresiones RIGHT_SHIFT expresiones
    | expresiones PLUS expresiones
    | expresiones MINUS expresiones
    | expresiones MULTIPLY expresiones
    | expresiones DIVIDE expresiones
    | expresiones FLOOR_DIV expresiones
    | expresiones MODULO expresiones
    | expresiones POWER expresiones
    | MINUS expresiones %prec UMINUS
    | PLUS expresiones %prec UMINUS
    | BIT_NOT expresiones %prec UMINUS
    | caso_base
    ;

/* ----------------------------------------------------------
   Casos base extendidos.
   Permite llamadas a funciones, acceso por índice,
   acceso a atributos y valores atómicos.
   ---------------------------------------------------------- */
caso_base
    : caso_base LPAREN lista_argumentos RPAREN
    | caso_base LBRACKET expresiones RBRACKET
    | caso_base DOT IDENTIFIER
    | atomo
    ;

/* ----------------------------------------------------------
   Lista opcional de argumentos.
   Puede estar vacía o contener uno o más argumentos
   separados por coma.
   ---------------------------------------------------------- */
lista_argumentos
    : /* vacío (epsilon) */
    | sublista_argumentos
    ;

/* ----------------------------------------------------------
   Secuencia de argumentos.
   Permite un argumento individual o varios argumentos
   separados por coma.
   ---------------------------------------------------------- */
sublista_argumentos
    : argumento
    | sublista_argumentos COMMA argumento
    ;

/* ----------------------------------------------------------
   Tipos de argumentos permitidos en llamadas o definiciones.
   Incluye argumentos normales, nombrados, con anotación,
   valor por defecto, *args y **kwargs.
   ---------------------------------------------------------- */
argumento
    : expresiones
    | IDENTIFIER EQUAL expresiones
    | IDENTIFIER COLON expresiones
    | IDENTIFIER COLON expresiones EQUAL expresiones
    | MULTIPLY expresiones
    | POWER expresiones
    ;

/* ----------------------------------------------------------
   Elementos básicos (atómicos) de una expresión.
   Aquí se reconocen identificadores, literales, booleanos,
   agrupaciones con paréntesis, listas y diccionarios.
   ---------------------------------------------------------- */
atomo
    : IDENTIFIER
    | INT
    | FLOAT
    | SCIENTIFIC
    | STRING
    | TRUE
    | FALSE
    | NONE
    | LPAREN lista_argumentos RPAREN
    | LBRACKET lista_argumentos RBRACKET
    | LBRACE lista_diccionario RBRACE
    ;

/* ----------------------------------------------------------
   Lista opcional para diccionarios.
   Puede estar vacía o contener pares llave:valor.
   ---------------------------------------------------------- */
lista_diccionario
    : /* vacío (epsilon) */
    | sublista_diccionario
    ;

/* ----------------------------------------------------------
   Pares de diccionario separados por coma.
   Cada entrada tiene la forma llave:valor.
   ---------------------------------------------------------- */
sublista_diccionario
    : atomo COLON atomo
    | sublista_diccionario COMMA atomo COLON atomo
    ;

/* ----------------------------------------------------------
   Asignaciones.
   Permite asignación normal y asignación con anotación de tipo.
   ---------------------------------------------------------- */
asignaciones
    : objetivo_asignacion EQUAL expresiones
    | objetivo_asignacion COLON nombre_punto EQUAL expresiones
    | objetivo_asignacion COLON nombre_punto
    ;

/* ----------------------------------------------------------
   Define qué puede recibir una asignación.
   Puede ser una variable, un atributo de objeto o
   una posición indexada.
   ---------------------------------------------------------- */
objetivo_asignacion
    : IDENTIFIER
    | caso_base DOT IDENTIFIER
    | caso_base LBRACKET expresiones RBRACKET
    ;

/* ----------------------------------------------------------
   Nombres compuestos con punto (.)
   Sirve para rutas como modulo.submodulo.nombre
   o tipos anotados.
   ---------------------------------------------------------- */
nombre_punto
    : IDENTIFIER
    | nombre_punto DOT IDENTIFIER
    ;

/* ----------------------------------------------------------
   Declaración global.
   Reconoce el uso de 'global' seguido de uno o más
   identificadores.
   ---------------------------------------------------------- */
declaraciones_globales
    : GLOBAL lista_identificadores
    ;

/* ----------------------------------------------------------
   Lista de identificadores separados por comas.
   ---------------------------------------------------------- */
lista_identificadores
    : IDENTIFIER
    | lista_identificadores COMMA IDENTIFIER
    ;

/* ----------------------------------------------------------
   Sentencias de importación.
   Soporta import normal, alias con AS, from-import
   y wildcard import (*).
   ---------------------------------------------------------- */
imports
    : IMPORT nombre_punto
    | IMPORT nombre_punto AS IDENTIFIER
    | FROM nombre_punto IMPORT lista_importacion
    | FROM nombre_punto IMPORT MULTIPLY
    ;

/* ----------------------------------------------------------
   Lista de elementos importados.
   Permite importar nombres individuales, alias y varios
   elementos separados por coma.
   ---------------------------------------------------------- */
lista_importacion
    : IDENTIFIER
    | IDENTIFIER AS IDENTIFIER
    | lista_importacion COMMA IDENTIFIER
    | lista_importacion COMMA IDENTIFIER AS IDENTIFIER
    ;

/* ----------------------------------------------------------
   Sentencia return.
   Puede regresar sin valor o regresar una expresión.
   ---------------------------------------------------------- */
returns
    : RETURN
    | RETURN expresiones
    ;

/* ----------------------------------------------------------
   Sentencia delete.
   Elimina un objetivo válido (variable, atributo o índice).
   ---------------------------------------------------------- */
deletes
    : DEL objetivo_asignacion
    ;

/* ----------------------------------------------------------
   Sentencia assert.
   Valida que una expresión sea verdadera.
   ---------------------------------------------------------- */
assert
    : ASSERT expresiones
    ;

/* ----------------------------------------------------------
   Sentencia raise.
   Puede lanzar una excepción vacía o una expresión.
   ---------------------------------------------------------- */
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

/* ----------------------------------------------------------
   Definición de función.
   Permite funciones con decoradores, parámetros y
   opcionalmente tipo de retorno (-> tipo).
   ---------------------------------------------------------- */
func_def
    : lista_decoradores DEF IDENTIFIER LPAREN lista_argumentos RPAREN COLON indentacion
    | lista_decoradores DEF IDENTIFIER LPAREN lista_argumentos RPAREN MINUS GREATER_THAN nombre_punto COLON indentacion
    ;

/* ----------------------------------------------------------
   Lista opcional de decoradores.
   Puede estar vacía o contener decoradores simples o
   con argumentos.
   ---------------------------------------------------------- */
lista_decoradores
    : /* vacío (epsilon) */
    | lista_decoradores AT_SIGN nombre_punto NEWLINE
    | lista_decoradores AT_SIGN nombre_punto LPAREN lista_argumentos RPAREN NEWLINE
    ;

/* ----------------------------------------------------------
   Bloque indentado.
   Representa el cuerpo de clase, función, if, for, while y try.
   Contiene una o más declaraciones entre INDENT y DEDENT.
   ---------------------------------------------------------- */
indentacion
    : NEWLINE INDENT lista_declaraciones DEDENT
    ;

/* ----------------------------------------------------------
   Estructura condicional if.
   Reconoce un if con condición, bloque indentado,
   posibles elif y posible else.
   ---------------------------------------------------------- */
ifs
    : IF expresiones COLON indentacion elif else
    ;

/* ----------------------------------------------------------
   Parte opcional de elif.
   Puede no existir o contener una o más condiciones
   adicionales con su bloque.
   ---------------------------------------------------------- */
elif
    : /* vacío (epsilon) */
    | elif ELIF expresiones COLON indentacion
    ;

/* ----------------------------------------------------------
   Parte opcional de else.
   Puede estar vacía o contener un bloque alternativo.
   ---------------------------------------------------------- */
else
    : /* vacío (epsilon) */
    | ELSE COLON indentacion
    ;

/* ----------------------------------------------------------
   Ciclo for.
   Reconoce iteración sobre una expresión usando IN,
   con bloque indentado y else opcional.
   ---------------------------------------------------------- */
for
    : FOR objetivo_asignacion IN expresiones COLON indentacion else
    ;

/* ----------------------------------------------------------
   Ciclo while.
   Reconoce una condición, un bloque indentado
   y else opcional.
   ---------------------------------------------------------- */
while
    : WHILE expresiones COLON indentacion else
    ;

/* ----------------------------------------------------------
   Bloque try.
   Reconoce una sección try con bloque indentado,
   manejadores except y else opcional.
   ---------------------------------------------------------- */
trys
    : TRY COLON indentacion except else
    ;

/* ----------------------------------------------------------
   Manejo de excepciones.
   Permite except general, except con tipo de excepción
   y except con alias usando AS.
   ---------------------------------------------------------- */
except
    : except_tipados
    | except_tipados EXCEPT COLON indentacion
    | EXCEPT COLON indentacion
    ;

/* ----------------------------------------------------------
   Excepciones tipadas.
   Permite una o más cláusulas except con tipo de excepción,
   opcionalmente con alias AS.
   ---------------------------------------------------------- */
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

/* ----------------------------------------------------------
   FUNCIÓN: yyerror
   Manejo de errores sintácticos.
   Yacc/Bison llama a esta función automáticamente cuando
   encuentra un error en la estructura del código.

   Parámetros:
     s — mensaje de error generado por el parser
   ---------------------------------------------------------- */
void yyerror(const char *s) {
    fprintf(stderr,
        "Error sintáctico línea %d cerca de '%s': %s\n",
        yylineno,
        yytext,
        s);
}

/* ----------------------------------------------------------
   FUNCIÓN: main
   Punto de entrada del programa.

   1. Llama a yyparse() que inicia el análisis sintáctico.
   2. yyparse() internamente llama a yylex() para obtener
      tokens del analizador léxico.
   3. Si el análisis termina sin errores, muestra un mensaje
      de éxito; si no, muestra un mensaje de fallo.

   Retorna:
     0 si el análisis fue exitoso
     1 si hubo errores sintácticos
   ---------------------------------------------------------- */
int main(int argc, char *argv[]) {
    /* Si se proporcionó un archivo como argumento, redirigir stdin */
    if (argc > 1) {
        if (freopen(argv[1], "r", stdin) == NULL) {
            fprintf(stderr, "Error: no se pudo abrir el archivo: %s\n", argv[1]);
            return 1;
        }
    }

    /* yyparse() ejecuta el análisis sintáctico completo.
       Retorna 0 si no hubo errores, distinto de 0 si los hubo. */
    int resultado = yyparse();

    if (resultado == 0) {
        fprintf(stderr, "Análisis sintáctico completado exitosamente.\n");
    } else {
        fprintf(stderr, "El análisis sintáctico falló con errores.\n");
    }

    return resultado;
}
