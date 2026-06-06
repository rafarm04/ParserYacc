/* ============================================================
   ANALIZADOR LÉXICO PARA EL LENGUAJE TRITON
   ============================================================
   ¿Qué hace este archivo?
   Este archivo es el CORAZÓN del proyecto. Está escrito en
   el lenguaje "Flex" (.l), que es una herramienta que lee
   las reglas que tú defines aquí y genera automáticamente
   un programa en C capaz de leer código Triton y separarlo
   en "tokens" (piezas con significado).

   Un archivo Flex tiene TRES secciones separadas por "%%":
     SECCIÓN 1 (entre %{ y %} + definiciones): código C y
                variables que se van a usar en todo el programa.
     SECCIÓN 2 (entre %% y %%): las REGLAS. Cada regla dice
                "si ves este patrón, haz esta acción".
     SECCIÓN 3 (después del segundo %%): el main() y funciones
                adicionales de C.

   ENTRADA:  Un archivo de código Triton (.triton)
   SALIDA:   Este lexer ya NO produce JSON. Ahora funciona como
             subrutina del parser (yacc): en cada llamada a yylex()
             retorna el siguiente token, y para los literales guarda
             su entrada en la tabla de símbolos en yylval.entry.
             Las tablas de símbolos (identificadores, números y
             strings) se siguen construyendo en memoria.
   ============================================================ */


/* ============================================================
   CAMBIOS RESPECTO AL antiguo lexicalAnalyzer.l
   ============================================================
   Este archivo es una versión adaptada del lexer original para
   funcionar como subrutina del parser generado por Bison/yacc.
   En el lexer original, el analizador léxico era un programa
   independiente que producía un archivo JSON. Aquí, en cambio,
   yylex() es llamado por el parser cada vez que necesita el
   siguiente token: retorna el tipo de token como entero y, para
   los literales, deja su entrada en la tabla de símbolos en
   yylval.entry para que el parser pueda acceder a ella.

   --- LO QUE SE ELIMINÓ Y POR QUÉ ---

   1. struct TokenEntry / token_list[] / token_count
      El lexer original acumulaba todos los tokens en un arreglo
      para luego volcarlos al JSON. El parser los consume uno a
      uno en tiempo real, por lo que no existe ningún arreglo
      donde almacenarlos ni un contador que llevar.

   2. enum TokenId  { TOK_DEF=1, ..., TOK_DEDENT=66 }
      Las constantes de token (DEF, FOR, IDENTIFIER, etc.) ahora
      provienen de y.tab.h, el archivo que Bison genera a partir
      de la gramática. Definirlas de nuevo aquí crearía conflictos
      de nombres y haría el código dependiente de dos fuentes de
      verdad distintas.

   3. función print_json_string
      Era una utilidad exclusiva para escapar strings al formato
      JSON. Sin salida JSON, no tiene ningún uso.

   4. función token_id_from_name
      Convertía el nombre textual de un token ("PLUS", "DEF"...)
      a su número entero. Solo era necesaria para add_token, que
      también fue eliminada (ver punto 5).

   5. función add_token
      Registraba cada token reconocido en token_list[] junto con
      su entrada en la tabla de símbolos. Al eliminar token_list,
      esta función deja de tener sentido. El parser recibe el
      tipo de token directamente mediante el valor de retorno de
      yylex(), y el valor semántico (entry) mediante yylval.

   6. función print_results
      Imprimía el JSON final con token_ids, symbol_tables y
      tokens. Sin lista de tokens ni necesidad de JSON, no hay
      nada que imprimir al finalizar el análisis léxico.

   7. Llamadas a add_token en todas las reglas de la sección 2
      Cada regla del lexer original tenía una llamada a
      add_token("NOMBRE", entry) antes del return. Al eliminar
      add_token y token_list, esas llamadas se eliminaron en
      todas las reglas: keywords, operadores, delimitadores,
      literales, la regla de salto de línea y la regla <<EOF>>.

   8. main() 
      El punto de entrada del programa es el main() del parser
      (generado junto con Bison o escrito en un archivo .y
      separado). El lexer solo expone yylex() como interfaz.

   --- LO QUE SE CONSERVÓ ---

   - Las tres tablas de símbolos (identifiers, numbers, strings)
     y sus funciones add_identifier / add_number / add_string,
     porque el parser sí necesita resolver los valores de los
     literales.
   - Todas las expresiones regulares y el orden de las reglas,
     que son independientes del destino de los tokens.
   ============================================================ */


/* ============================================================
   SECCIÓN 1 — CÓDIGO C Y DEFINICIONES
   Todo lo que esté entre %{ y %} se copia tal cual al
   archivo C que Flex genera. Aquí ponemos: includes,
   structs, variables globales y funciones auxiliares.
   ============================================================ */
%{

 /* ------------------------------------------------------------
   INCLUDES — librerías estándar de C que necesitamos
   ------------------------------------------------------------ */
    #include <stdio.h>   /* Para printf(), fprintf(), freopen() — imprimir y abrir archivos */
    #include <stdlib.h>  /* Para exit() — salir del programa con un código de error         */
    #include <string.h>  /* Para strcmp(), strncpy(), strlen(), etc. — manipular strings    */
    #include "y.tab.h"   /* Archivo con las constantes de los tokens */


 /* ------------------------------------------------------------
   CONSTANTES — límites máximos del programa
   ------------------------------------------------------------ */
    /* Número máximo de filas que puede tener cada tabla de símbolos.
       Si el código Triton tiene más de 4096 identificadores distintos,
       el programa mostrará un error. En la práctica nunca se llega a esto. */
    #define MAX_ENTRIES    4096

    /* Longitud máxima en caracteres que puede tener un lexema (una palabra).
       Por ejemplo, un nombre de variable no puede tener más de 255 letras. */
    #define MAX_LEXEME_LEN  256


 /* ------------------------------------------------------------
   STRUCTS — las "plantillas" de cada fila de las tablas

   Un struct en C es como un molde para guardar varios datos
   juntos. Aquí definimos cómo se ve cada fila de cada tabla.
   ------------------------------------------------------------ */

    /* Plantilla para UNA FILA de la tabla de identificadores.
       Un identificador es cualquier nombre de variable o función,
       por ejemplo: "x", "mi_variable", "softmax_kernel" */
    typedef struct {
        int  entry;                  /* Número de entrada en la tabla, empieza en 1 */
        char lexeme[MAX_LEXEME_LEN]; /* El texto del identificador, ej: "mi_variable" */
    } IdentifierEntry;               /* Le ponemos el nombre "IdentifierEntry" a este molde */

    /* Plantilla para UNA FILA de la tabla de números.
       Guardamos el número tal como aparece en el código y su tipo.
       Ejemplos: 42 (int), 3.14 (float), 1e-5 (scientific) */
    typedef struct {
        int  entry;                  /* Número de entrada en la tabla, empieza en 1   */
        char lexeme[MAX_LEXEME_LEN]; /* El texto del número, ej: "3.14" o "1e-05"     */
        char type[16];               /* El tipo: "int", "float" o "scientific"         */
    } NumberEntry;

    /* Plantilla para UNA FILA de la tabla de strings.
       Un string es texto entre comillas, ej: "hola" o 'mundo'.
       Las comillas se quitan antes de guardarlo. */
    typedef struct {
        int  entry;                  /* Número de entrada en la tabla, empieza en 1   */
        char lexeme[MAX_LEXEME_LEN]; /* El texto sin comillas, ej: hola               */
    } StringEntry;


 /* ------------------------------------------------------------
   TABLAS DE SÍMBOLOS — los arreglos donde guardamos los datos

   Cada tabla es un arreglo de su struct correspondiente.
   "static" significa que la variable solo existe dentro de
   este archivo; nadie de afuera puede tocarla.
   ------------------------------------------------------------ */
    static IdentifierEntry identifiers[MAX_ENTRIES]; /* Tabla de identificadores: hasta 4096 filas */
    static NumberEntry     numbers[MAX_ENTRIES];     /* Tabla de números: hasta 4096 filas         */
    static StringEntry     strings[MAX_ENTRIES];     /* Tabla de strings: hasta 4096 filas         */




 /* ------------------------------------------------------------
   CONTADORES — llevan la cuenta de cuántas filas hay en cada tabla
   ------------------------------------------------------------ */
    static int id_count    = 0; /* Cuántos identificadores distintos se han encontrado */
    static int num_count   = 0; /* Cuántos números distintos se han encontrado         */
    static int str_count   = 0; /* Cuántos strings distintos se han encontrado         */


 /* ------------------------------------------------------------
   CAMBIO: SISTEMA DE INDENTACIÓN Y COLA DE TOKENS PENDIENTES

   Para que el parser pueda reconocer bloques indentados
   (como el cuerpo de un if, while, def, etc.), el lexer
   necesita emitir tokens INDENT y DEDENT.

   Problema: Flex solo puede devolver UN token por regla,
   pero al des-indentar puede haber VARIOS DEDENTs seguidos.
   Ejemplo:
       if x:          →  NEWLINE, INDENT
           if y:      →  NEWLINE, INDENT
               pass   →  NEWLINE, DEDENT, DEDENT (¡dos!)
       z = 1

   Solución: usamos una COLA (queue) de tokens pendientes.
   Cuando hay múltiples tokens que emitir, los encolamos
   y los devolvemos uno por uno en llamadas sucesivas.
   ------------------------------------------------------------ */

    /* Pila de niveles de indentación.
       indent_stack[0] = 0 significa que el nivel base es columna 0.
       Cada vez que la indentación aumenta, se empuja el nuevo nivel.
       Cada vez que disminuye, se sacan niveles hasta coincidir. */
    #define MAX_INDENT_LEVELS 128
    static int indent_stack[MAX_INDENT_LEVELS] = {0};
    static int indent_top = 0;  /* Índice del tope de la pila (empieza en 0) */

    /* Cola circular de tokens pendientes.
       Cuando necesitamos emitir varios tokens (ej: NEWLINE + 2 DEDENTs),
       encolamos los que no pudimos devolver inmediatamente.
       El wrapper yylex() los desencola antes de llamar a Flex. */
    static int token_queue[MAX_INDENT_LEVELS];
    static int queue_front = 0;  /* Índice del frente de la cola */
    static int queue_size  = 0;  /* Cuántos tokens hay en la cola */

    /* Función para encolar un token pendiente */
    static void enqueue_token(int token) {
        token_queue[(queue_front + queue_size) % MAX_INDENT_LEVELS] = token;
        queue_size++;
    }

    /* Función para desencolar el siguiente token pendiente */
    static int dequeue_token(void) {
        int token = token_queue[queue_front];
        queue_front = (queue_front + 1) % MAX_INDENT_LEVELS;
        queue_size--;
        return token;
    }




/* ============================================================
   FUNCIONES AUXILIARES
   Son funciones de C que usamos dentro de las reglas de Flex.
   Se declaran aquí (en la sección 1) para que estén disponibles
   cuando Flex las llame desde la sección 2.
   ============================================================ */





/* ------------------------------------------------------------
   FUNCIÓN: add_identifier
   ¿Qué hace?
     Agrega un identificador a la tabla de identificadores
     y devuelve su número de entrada.
     Si el identificador ya existe, devuelve su entrada existente
     (no lo duplica).

   Ejemplo:
     Primera vez que aparece "x"  → lo agrega, devuelve 1
     Segunda vez que aparece "x"  → ya existe, devuelve 1
     Primera vez que aparece "y"  → lo agrega, devuelve 2
   ------------------------------------------------------------ */
    static int add_identifier(const char* lexeme) {
        int i;

        /* Recorremos la tabla buscando si el lexema ya existe */
        for (i = 0; i < id_count; i++)
            if (strcmp(identifiers[i].lexeme, lexeme) == 0)
                return identifiers[i].entry; /* Ya existe, devolvemos su número */

        /* Si llegamos aquí, el lexema es nuevo */

        /* Verificamos que la tabla no esté llena */
        if (id_count >= MAX_ENTRIES) {
            fprintf(stderr, "Error: tabla de identificadores llena.\n");
            exit(1); /* Terminamos el programa con error */
        }

        /* Guardamos el nuevo identificador en la siguiente posición libre */
        identifiers[id_count].entry = id_count + 1; /* Las entradas empiezan en 1, no en 0 */

        /* strncpy copia el texto del lexema a la tabla.
           El -1 es para dejar espacio al carácter de fin de string '\0' */
        strncpy(identifiers[id_count].lexeme, lexeme, MAX_LEXEME_LEN - 1);

        /* Nos aseguramos de que el string termine correctamente */
        identifiers[id_count].lexeme[MAX_LEXEME_LEN - 1] = '\0';

        /* Incrementamos el contador y devolvemos el número de entrada */
        return ++id_count; /* ++ antes significa: primero suma 1, luego devuelve el valor */
    }


/* ------------------------------------------------------------
   FUNCIÓN: add_number
   ¿Qué hace?
     Igual que add_identifier pero para números.
     Además recibe el tipo del número ("int", "float" o "scientific")
     para guardarlo en la columna "type" de la tabla.

   El tipo se decide en la sección de reglas (sección 2),
   no aquí, porque Flex sabe cuál regla disparó.
   ------------------------------------------------------------ */
    static int add_number(const char* lexeme, const char* type_str) {
        int i;

        /* Buscamos si este número exacto ya fue visto antes */
        for (i = 0; i < num_count; i++)
            if (strcmp(numbers[i].lexeme, lexeme) == 0) return numbers[i].entry;

        /* Si es nuevo, verificamos que la tabla no esté llena */
        if (num_count >= MAX_ENTRIES) {
            fprintf(stderr, "Error: tabla de números llena.\n");
            exit(1);
        }

        /* Guardamos el número y su tipo en la tabla */
        numbers[num_count].entry = num_count + 1;
        strncpy(numbers[num_count].lexeme, lexeme, MAX_LEXEME_LEN - 1);
        numbers[num_count].lexeme[MAX_LEXEME_LEN - 1] = '\0';
        strncpy(numbers[num_count].type, type_str, 15); /* El campo type tiene solo 16 chars */
        numbers[num_count].type[15] = '\0';

        return ++num_count;
    }


/* ------------------------------------------------------------
   FUNCIÓN: add_string
   ¿Qué hace?
     Igual que add_identifier pero para strings.
     Además, QUITA las comillas antes de guardar el texto.

   ¿Por qué quitar las comillas?
     El código fuente tiene: "hola mundo"
     Pero en la tabla de símbolos queremos guardar: hola mundo
     Las comillas son parte de la sintaxis, no del valor.

   Funciona tanto con comillas dobles " como simples '
   ------------------------------------------------------------ */
    static int add_string(const char* lexeme) {
        int i;
        size_t len = strlen(lexeme); /* Longitud total del string incluyendo comillas */
        const char* start = lexeme;  /* Por defecto empezamos desde el principio      */
        size_t copy_len = len;       /* Por defecto copiamos todo                     */

        /* Si el string empieza y termina con el mismo tipo de comilla,
           ajustamos para saltarnos las comillas */
        if (len >= 2 &&
            (lexeme[0] == '"' || lexeme[0] == '\'') && /* Comienza con " o ' */
            lexeme[len-1] == lexeme[0]) {               /* Termina con el mismo tipo */
            start    = lexeme + 1;  /* Empezamos un carácter después de la comilla inicial */
            copy_len = len - 2;     /* Copiamos dos caracteres menos (quitamos ambas comillas) */
        }

        /* Nos aseguramos de no pasarnos del límite */
        if (copy_len >= MAX_LEXEME_LEN) copy_len = MAX_LEXEME_LEN - 1;

        /* Buscamos si este string ya existe en la tabla */
        for (i = 0; i < str_count; i++)
            if (strncmp(strings[i].lexeme, start, copy_len) == 0 &&
                strings[i].lexeme[copy_len] == '\0')
                return strings[i].entry;

        /* Si es nuevo, lo guardamos */
        if (str_count >= MAX_ENTRIES) {
            fprintf(stderr, "Error: tabla de strings llena.\n");
            exit(1);
        }
        strings[str_count].entry = str_count + 1;
        strncpy(strings[str_count].lexeme, start, copy_len); /* Copiamos sin comillas */
        strings[str_count].lexeme[copy_len] = '\0';

        return ++str_count;
    }





 /* ------------------------------------------------------------
   CAMBIO: RENOMBRAR FUNCIÓN DE FLEX Y CREAR WRAPPER yylex()

   Flex genera automáticamente una función llamada yylex().
   Con YY_DECL la renombramos a internal_yylex() para poder
   crear nuestro propio yylex() que actúa como intermediario.

   ¿Por qué?
   Bison llama a yylex() cada vez que necesita un token.
   Nuestro wrapper revisa primero si hay tokens pendientes
   en la cola (por ejemplo, múltiples DEDENTs). Si los hay,
   los devuelve sin llamar a Flex. Si no, llama a Flex
   normalmente a través de internal_yylex().

   Flujo:
     Bison pide token → yylex() → ¿cola vacía?
       SÍ  → llama internal_yylex() (Flex) → token
       NO  → desencola token pendiente → token
   ------------------------------------------------------------ */
    #define YY_DECL static int internal_yylex(void)

    /* Declaración adelantada — Flex generará esta función */
    static int internal_yylex(void);

    /* Wrapper que Bison llama.
       Primero desencola tokens pendientes; si no hay, llama a Flex. */
    int yylex(void) {
        if (queue_size > 0) {
            return dequeue_token();
        }
        return internal_yylex();
    }

/* Fin de la sección %{ ... %}  — aquí termina el código C de la sección 1 */
%}


/* ============================================================
   OPCIONES DE FLEX
   ============================================================ */

/* noyywrap: por defecto Flex llama a yywrap() cuando termina el archivo
   para preguntar si hay más archivos que leer. Con "noyywrap" le decimos
   que no, solo hay un archivo. Sin esto el código no compilaría. */
/* yylineno: le pedimos a Flex que cuente las líneas automáticamente y
   guarde el número en la variable yylineno. La usamos en el mensaje de error. */
%option noyywrap yylineno


/* ============================================================
   DEFINICIONES DE PATRONES (macros de expresiones regulares)

   Aquí definimos "alias" para expresiones regulares complejas
   que vamos a usar en las reglas. Es como crear variables
   para no repetir el mismo patrón en múltiples lugares.

   Sintaxis: NOMBRE   patron
   Uso posterior en reglas: {NOMBRE}
   ============================================================ */

/* LETTER: cualquier letra (mayúscula o minúscula) o guión bajo _.
   Los identificadores en Python/Triton pueden empezar con letra o _. */
LETTER  [a-zA-Z_]

/* DIGIT: cualquier dígito del 0 al 9 */
DIGIT   [0-9]

/* ID: patrón para identificadores (nombres de variables/funciones).
   Regla: debe empezar con LETTER, seguido de cero o más LETTER o DIGIT.
   Ejemplos válidos: x, mi_var, BLOCK_SIZE, _privado, var123
   Ejemplos inválidos: 123var (empieza con número), mi-var (guión no permitido) */
ID      {LETTER}({LETTER}|{DIGIT})*

/* SCI: número en notación científica.
   Partes: dígitos, punto decimal OPCIONAL con más dígitos,
           letra e o E, signo + o - OPCIONAL, dígitos del exponente.
   Ejemplos: 1e5, 3.14e-2, 1E+10, 2.5e8 */
SCI     {DIGIT}+(\.[0-9]+)?[eE][+-]?{DIGIT}+

/* FLOAT: número con punto decimal (no científico).
   Tres formas válidas separadas por |:
     {DIGIT}+\.{DIGIT}+ → dígitos, punto, dígitos    (ej: 3.14)
     {DIGIT}+\.         → dígitos, punto solo         (ej: 3.)
     \.{DIGIT}+         → punto, dígitos              (ej: .5)  */
FLOAT   {DIGIT}+\.{DIGIT}+|{DIGIT}+\.|\.{DIGIT}+

/* INT: uno o más dígitos.
   Ejemplos: 0, 42, 1000 */
INT     {DIGIT}+

/* STR_DQ: string con comillas DOBLES.
   Partes: " al inicio,
           cero o más caracteres que sean: cualquier char excepto \, \n y "
           O una secuencia de escape (\ seguido de cualquier char),
           " al final.
   Esto permite strings como: "hola", "salto\n", "comilla\"" */
STR_DQ  \"([^\\\n\"]|\\.)*\"

/* STR_SQ: igual pero con comillas SIMPLES.
   Permite strings como: 'hola', 'inf', '-inf' */
STR_SQ  \'([^\\\n\']|\\.)*\'


/* ============================================================
   SECCIÓN 2 — REGLAS DE LEX
   ============================================================
   Esta es la sección más importante. Aquí definimos qué hacer
   cuando Flex encuentra cada patrón en el código fuente.

   Formato de cada regla:
     patron   { acción en C; }

   Flex lee el código fuente de izquierda a derecha y aplica
   la PRIMERA regla que coincida con el texto actual.
   Si dos reglas coinciden, gana la más LARGA (maximal munch).

   Por eso el ORDEN importa:
     - Keywords ANTES que identificadores (para que "def" sea
       DEF y no IDENTIFIER)
     - Operadores compuestos ANTES que simples ("==" antes que "=")
     - SCI y FLOAT ANTES que INT (para no consumir solo los dígitos)

   La variable especial "yytext" contiene el texto que acaba
   de ser reconocido por la regla actual.
   ============================================================ */

%%

 /* ------------------------------------------------------------
   CAMBIO: MANEJO DE ESPACIOS EN BLANCO Y SALTOS DE LÍNEA

   Antes: [ \t\r\n]+  ;  ← se ignoraba TODO el whitespace.
   Ahora: separamos los saltos de línea (\n) del resto porque
   el parser necesita tokens NEWLINE, INDENT y DEDENT.

   [ \t\r]+  → espacios y tabs DENTRO de una línea se ignoran.
   \n[ ]*   → un salto de línea seguido de espacios de indentación
              se procesa para detectar cambios de nivel.

   Algoritmo de indentación:
     1. Contar los espacios después del \n
     2. Comparar con el tope de la pila de indentación
     3. Si hay MÁS espacios → emitir INDENT (nivel más profundo)
     4. Si hay MENOS espacios → emitir DEDENT(s) (volver atrás)
     5. Si son IGUALES → solo NEWLINE (misma línea lógica)
   ------------------------------------------------------------ */
[ \t\r]+    ;   /* Espacios y tabs dentro de una línea → ignorar */

 /* Salto de línea seguido de la indentación de la siguiente línea.
   El patrón \n([ ]*\n)*[ ]* consume el \n, luego salta líneas
   en blanco intermedias ([ ]*\n)* y finalmente captura los
   espacios de indentación de la primera línea con contenido.
   Esto evita que las líneas vacías generen DEDENTs prematuros. */
\n([ ]*\n)*[ ]*  {
                /* Contar espacios de la ÚLTIMA línea (la que tiene contenido).
                   Buscamos el último \n en yytext y contamos los espacios
                   que hay después de él. */
                int i;
                int last_newline = 0;
                for (i = 0; i < yyleng; i++) {
                    if (yytext[i] == '\n') last_newline = i;
                }
                int spaces = yyleng - last_newline - 1;
                int current_indent = indent_stack[indent_top];

                /* Registrar el NEWLINE en la lista JSON de tokens */
                

                if (spaces > current_indent) {
                    /* La indentación AUMENTÓ → emitir INDENT.
                       Empujamos el nuevo nivel a la pila. */
                    if (indent_top + 1 >= MAX_INDENT_LEVELS) {
                        fprintf(stderr,
                            "Error: indentación demasiado profunda en línea %d\n",
                            yylineno);
                        exit(1);
                    }
                    indent_stack[++indent_top] = spaces;
                    
                    /* Encolamos INDENT; retornamos NEWLINE ahora */
                    enqueue_token(INDENT);
                    return NEWLINE;

                } else if (spaces < current_indent) {
                    /* La indentación DISMINUYÓ → emitir uno o más DEDENTs.
                       Sacamos niveles de la pila hasta coincidir. */
                    while (indent_top > 0 && indent_stack[indent_top] > spaces) {
                        indent_top--;
                        
                        enqueue_token(DEDENT);
                    }
                    /* Verificar que el nivel coincida con alguno previo */
                    if (indent_stack[indent_top] != spaces) {
                        fprintf(stderr,
                            "Error: indentación inconsistente en línea %d\n",
                            yylineno);
                    }
                    return NEWLINE;

                } else {
                    /* Misma indentación → solo NEWLINE */
                    return NEWLINE;
                }
            }

 /* ------------------------------------------------------------
   COMENTARIOS — se ignoran, no generan tokens

   #[^\n]*  significa: # seguido de cualquier carácter excepto salto de línea
   Todo lo que va después del # en una línea es comentario en Python/Triton.
   ------------------------------------------------------------ */
#[^\n]*     ;   /* Comentario: desde # hasta el fin de la línea → ignorar */


 /* ------------------------------------------------------------
   PALABRAS RESERVADAS

   IMPORTANTE: estas reglas van ANTES que la regla {ID}
   porque si {ID} fuera primero, la palabra "def" se reconocería
   como un IDENTIFIER en vez de como la keyword DEF.

   Flex aplica la regla más larga; si hay empate de longitud,
   aplica la que aparece primero en el archivo.

   Cada regla simplemente hace "return TOKEN;" para entregarle
   ese token al parser. Las keywords no se guardan en la tabla de
   símbolos, por eso no llaman a ninguna funcion add_*.
   ------------------------------------------------------------ */
"def"       { return DEF;      } /* Declaración de función           */
"for"       { return FOR;      } /* Bucle for                        */
"if"        { return IF;       } /* Condicional if                   */
"else"      { return ELSE;     } /* Rama else del condicional        */
"elif"      { return ELIF;     } /* Else-if encadenado               */
"while"     { return WHILE;    } /* Bucle while                      */
"import"    { return IMPORT;   } /* Importar módulo                  */
"as"        { return AS;       } /* Alias en import                  */
"in"        { return IN;       } /* Pertenencia en for               */
"True"      { return TRUE;     } /* Booleano verdadero (con T mayúsc)*/
"False"     { return FALSE;    } /* Booleano falso (con F mayúsc)    */
"None"      { return NONE;     } /* Valor nulo (con N mayúsc)        */
"return"    { return RETURN;   } /* Retornar valor                   */
"break"     { return BREAK;    } /* Salir de bucle                   */
"continue"  { return CONTINUE; } /* Siguiente iteración              */
"pass"      { return PASS;     } /* Bloque vacío                     */
"and"       { return AND;      } /* Operador lógico Y                */
"or"        { return OR;       } /* Operador lógico O                */
"not"       { return NOT;      } /* Negación lógica                  */
"is"        { return IS;       } /* Comparar identidad               */
"assert"    { return ASSERT;   } /* Verificar condición              */
"from"      { return FROM;     } /* from X import Y                  */
"try"       { return TRY;      } /* Bloque try                       */
"except"    { return EXCEPT;   } /* Capturar excepción               */
"global"    { return GLOBAL;   } /* Declarar variable global         */
"raise"     { return RAISE;    } /* Lanzar excepción                 */
"del"       { return DEL;    } /* Eliminar variable                */


 /* ------------------------------------------------------------
   OPERADORES COMPUESTOS (dos caracteres)

   DEBEN ir ANTES que los operadores de un solo carácter.
   Razón (maximal munch): si el código dice "==", Flex intenta
   hacer coincidir el patrón más largo posible.
     - Si "=" está antes que "==", Flex reconoce "=" y luego
       otro "=" → dos tokens de asignación. INCORRECTO.
     - Si "==" está antes que "=", Flex reconoce "==" → un
       token de igualdad. CORRECTO.
   ------------------------------------------------------------ */
"**"        { return POWER;      } /* Potencia: 2**3 = 8          */
"//"        { return FLOOR_DIV;  } /* División entera: 7//2 = 3   */
"<<"        { return LEFT_SHIFT;  } /* Desplazamiento izquierdo bits*/
">>"        { return RIGHT_SHIFT; } /* Desplazamiento derecho bits  */
"=="        { return DOUBLE_EQUAL;} /* Comparación de igualdad      */
"!="        { return NOT_EQUAL;  } /* Diferente de                 */
"<="        { return LESS_EQUAL;  } /* Menor o igual                */
">="        { return GREATER_EQUAL;} /* Mayor o igual                */


 /* ------------------------------------------------------------
   OPERADORES SIMPLES (un carácter)
   ------------------------------------------------------------ */
"+"         { return PLUS;} /* Suma                          */
"-"         { return MINUS;     } /* Resta                         */
"*"         { return MULTIPLY;  } /* Multiplicación                */
"/"         { return DIVIDE;    } /* División                      */
"%"         { return MODULO;    } /* Módulo / residuo              */
"="         { return EQUAL;     } /* Asignación                    */
"<"         { return LESS_THAN; } /* Menor que                     */
">"         { return GREATER_THAN;} /* Mayor que                     */
"&"         { return BIT_AND;   } /* AND a nivel de bits           */
"|"         { return BIT_OR;    } /* OR a nivel de bits            */
"~"         { return BIT_NOT;   } /* NOT a nivel de bits           */
"^"         { return BIT_XOR;   } /* XOR a nivel de bits           */


 /* ------------------------------------------------------------
   DELIMITADORES (símbolos de estructura, no operadores)
   ------------------------------------------------------------ */
"."         { return DOT;     } /* Punto: tl.load               */
","         { return COMMA;   } /* Coma: separa argumentos      */
":"         { return COLON;   } /* Dos puntos: inicio de bloque */
"@"         { return AT_SIGN; } /* Arroba: decorador @triton.jit*/
"("         { return LPAREN;  } /* Paréntesis de apertura       */
")"         { return RPAREN;  } /* Paréntesis de cierre         */
"["         { return LBRACKET;} /* Corchete de apertura         */
"]"         { return RBRACKET;} /* Corchete de cierre           */
"{"         { return LBRACE;  } /* Llave de apertura            */
"}"         { return RBRACE;  } /* Llave de cierre              */


 /* ------------------------------------------------------------
   LITERALES (tokens que SÍ se guardan en tabla de símbolos)

   ORDEN OBLIGATORIO:
     1. STR_DQ y STR_SQ primero — para que las comillas no sean
        confundidas con otros patrones.
     2. SCI antes que FLOAT antes que INT — porque un número
        científico como "1e5" también coincide con INT (el "1").
        Si INT fuera primero, consumiría solo "1" y el "e5" daría error.

   add_string(yytext) y add_number(yytext, tipo) devuelven el
   número de entrada en la tabla. Ese número se guarda en
   yylval.entry para que el parser pueda acceder a él, y luego
   se retorna el token correspondiente.
   ------------------------------------------------------------ */
{STR_DQ}    { yylval.entry = add_string(yytext);
              return STRING;    } /* CAMBIO: se agrega yylval.entry y return STRING */
{STR_SQ}    { yylval.entry = add_string(yytext);
              return STRING;    } /* CAMBIO: se agrega yylval.entry y return STRING */
{SCI}       { yylval.entry = add_number(yytext, "scientific");
              return SCIENTIFIC;} /* CAMBIO: se agrega yylval.entry y return SCIENTIFIC */
{FLOAT}     { yylval.entry = add_number(yytext, "float");
              return FLOAT;     } /* CAMBIO: se agrega yylval.entry y return FLOAT */
{INT}       { yylval.entry = add_number(yytext, "int");
              return INT;      } /* Guarda la entrada en yylval.entry y retorna INT */
{ID}        { yylval.entry = add_identifier(yytext); 
              return IDENTIFIER;} /* CAMBIO: se agrega yylval.entry y return IDENTIFIER */


 /* ------------------------------------------------------------
   CAMBIO: MANEJO DE FIN DE ARCHIVO (EOF)

   Cuando Flex llega al final del archivo, puede haber bloques
   indentados que nunca se cerraron. Por ejemplo:
     def f():
         return 1
     (fin de archivo)  ← falta el DEDENT para cerrar el def

   <<EOF>> es una regla especial de Flex que se activa al llegar
   al final del input. Aquí emitimos un NEWLINE final y todos
   los DEDENTs necesarios para cerrar los bloques abiertos.
   ------------------------------------------------------------ */
<<EOF>>     {
                /* Emitir NEWLINE final si hay bloques abiertos */
                if (indent_top > 0) {
                    
                    while (indent_top > 0) {
                        indent_top--;
                        
                        enqueue_token(DEDENT);
                    }
                    enqueue_token(0); /* 0 = EOF para Bison */
                    return NEWLINE;
                }
                return 0; /* 0 indica fin de archivo a Bison */
            }


 /* ------------------------------------------------------------
   REGLA DE ERROR — captura cualquier carácter no reconocido

   El punto "." en Flex coincide con CUALQUIER carácter que
   no haya sido reconocido por ninguna regla anterior.
   Esto incluye caracteres como $, ?, !, etc. que no son
   parte del lenguaje Triton.

   yytext: el carácter inválido (Flex lo pone aquí automáticamente)
   yylineno: el número de línea actual (disponible gracias a %option yylineno)
   fprintf(stderr,...): imprime el error en la consola (no en el JSON)
   ------------------------------------------------------------ */
.           { fprintf(stderr, "Error léxico - carácter no reconocido: '%s' en la línea %d\n",
                      yytext, yylineno); }

%%
/* Fin de la sección 2 — aquí terminan las reglas de Flex */


/* ============================================================
   SECCIÓN 3 — CÓDIGO C DEL USUARIO
   Aquí va el main() y cualquier función extra.
   Este código se copia al final del archivo C generado por Flex.
   ============================================================ */

