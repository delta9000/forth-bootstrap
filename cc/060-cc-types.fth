\ 060-cc-types.fth — C type encoding for the C-subset compiler.
\
\ A type is one machine word:
\   bits[ 0.. 7] = pointer depth (0 = scalar T, 1 = T*, 2 = T**, ...)
\   bits[ 8..15] = always 0
\   bits[16..31] = base kind (one of ty-* below)
\
\ Struct and function types use base = ty-struct / ty-func.  The type word
\ does not say which struct: the descriptor pointer lives in the symbol
\ table — the tag's sk-struct entry keeps it in val, and a struct-typed
\ variable keeps it in its struct-desc cell (070-cc-sym.fth) — and in a
\ field record's pointee slot (below).  The caller resolves it before any
\ size-of/field-offset query.
\
\ Depends on 010-lib.fth: constant, variable, if,/then,/else,, exit,,
\   begin,/while,/repeat,, +, -, *, /, =, dup, swap, drop, and, or, >, 1+,
\   @, !, c!, over; 020-cc-arena.fth: cc-check-cap, cc-alloc.

0 constant ty-void
1 constant ty-char
2 constant ty-int
3 constant ty-struct
4 constant ty-func
5 constant ty-short
6 constant ty-long
7 constant ty-float
8 constant ty-double
9 constant ty-uchar
10 constant ty-ushort
11 constant ty-uint
12 constant ty-ulong
13 constant ty-ldouble
14 constant ty-array
\ The long long kinds rank above long.
15 constant ty-llong
16 constant ty-ullong
\ C99 _Bool: one byte holding 0 or 1, an unsigned type of lowest rank.
\ Conversion to it tests for nonzero; storage and loads are a byte's.
17 constant ty-bool

\ Array nodes carry element type/descriptor, dimensions, size and alignment.
\ The last cell is the elements' qualifier set (110's cc-qualifier-bit:
\ const 1, volatile 2, restrict 4), 0 when unqualified: a pointer to the
\ node then points to qualified elements, as a pointer to const T would.
: cc-ad-type @ ;
: cc-ad-desc 8 + @ ;
: cc-ad-count 16 + @ ;
: cc-ad-inner 24 + @ ;
: cc-ad-size 32 + @ ;
: cc-ad-align 40 + @ ;

\ ty-make ( base ptrdepth -- ty )  Pack base and ptr-depth into one word.
: ty-make
  swap 65536 *  swap +  ;                     \ (base << 16) | ptr-depth

\ ty-base ( ty -- base )  Extract the base kind (bits 16..31).
: ty-base
  65536 /  65535 and ;                        \ shift right 16, mask low 16

\ ty-ptr ( ty -- depth )  Extract pointer depth (bits 0..7).
: ty-ptr
  255 and ;

\ ty-size ( ty -- bytes )  Scalar/pointer storage size, not aggregate size.
\ The caller resolves struct descriptors before asking their size/alignment.
\ The model is ILP32: int, long and pointers are 4 bytes, long long is 8.
\ A float, double or long double travels as its bits in an 8-byte cell;
\ there is no floating-point arithmetic.  Every other size, struct layout,
\ sizeof and pointer step in the compiler comes from here and ty-align.
: ty-size
  dup ty-ptr if, drop 4 exit, then,
  ty-base
  dup ty-void = if, drop 0 exit, then,
  dup ty-char = over ty-uchar = or over ty-bool = or if, drop 1 exit, then,
  dup ty-short = over ty-ushort = or if, drop 2 exit, then,
  dup ty-int = over ty-uint = or over ty-long = or over ty-ulong = or if,
    drop 4 exit,
  then,
  drop 8 ;

\ ty-unsigned? ( ty -- flag )  Pointers compare as unsigned addresses.
\ Plain char is signed.
: ty-unsigned?
  dup ty-ptr 0 > if, drop true exit, then,
  ty-base
  dup ty-uchar = over ty-ushort = or
  over ty-uint = or over ty-ulong = or over ty-ullong = or
  swap ty-bool = or ;

\ ty-long-long? ( ty -- flag )  Scalar long long, signed or unsigned.
: ty-long-long?
  dup ty-ptr if, drop 0 exit, then,
  ty-base dup ty-llong = swap ty-ullong = or ;

\ ty-align ( ty -- bytes )  The i386 System V alignment inside a struct:
\ the size, but never more than 4, so long long and double sit on 4-byte
\ boundaries; void uses 1.  Struct/union alignment is cc-sd-align, not the
\ type word's fallback.
: ty-align
  ty-size
  dup 0= if, drop 1 then,
  dup 4 > if, drop 4 then, ;

\ cc-integer-suffix ( addr len -- flag )  The one integer-suffix parser,
\ shared by literal typing below and the constant evaluator (100).  The
\ text addr len starts at the suffix's first letter; flag is true only if
\ all of it is one C suffix: an optional U on either side of an optional
\ l, L, ll or LL (C90 6.1.3.2 plus long long).  So 1LLL, 1lL, 1LUL and
\ 1uu are false.  cc-literal-unsigned and cc-literal-long (0, 1 or 2)
\ record what was read.
variable cc-literal-unsigned
variable cc-literal-long
: cc-integer-suffix-u ( addr len -- addr' len' )
  dup 0= if, exit, then,
  cc-literal-unsigned @ if, exit, then,
  over c@ dup [char] u = swap [char] U = or if,
    true cc-literal-unsigned ! swap 1+ swap 1-
  then, ;
: cc-integer-suffix-l ( addr len -- addr' len' )
  dup 0= if, exit, then,
  over c@ dup [char] l = swap [char] L = or 0= if, exit, then,
  1 cc-literal-long !
  over c@ >r swap 1+ swap 1-                      ( addr' len' ; R: letter )
  dup if,
    over c@ r@ = if, 2 cc-literal-long ! swap 1+ swap 1- then,
  then,
  r> drop ;
: cc-integer-suffix ( addr len -- flag )
  0 cc-literal-unsigned ! 0 cc-literal-long !
  cc-integer-suffix-u cc-integer-suffix-l cc-integer-suffix-u
  nip 0= ;

\ cc-integer-suffix-letter? ( c -- flag )  u, U, l or L.
: cc-integer-suffix-letter?
  dup [char] u = over [char] U = or
  over [char] l = or swap [char] L = or ;

\ cc-integer-suffix-start ( addr len -- addr' len' )  Step over the
\ digits to the first suffix letter, or to the end.
: cc-integer-suffix-start
  begin, dup while,
    over c@ cc-integer-suffix-letter? if, exit, then,
    swap 1+ swap 1-
  repeat, ;

\ cc-integer-literal-check ( -- )  Parse the current tk-num token's
\ suffix, the letters the lexer (050) kept after the digits; no hex digit
\ is one of them.  A malformed suffix is 240, the constant evaluator's
\ code for an unsupported constant form, in every expression context.
: cc-integer-literal-check
  tok-str-addr @ tok-str-len @ cc-integer-suffix-start
  cc-integer-suffix 0= if, 240 cc-die then, ;

\ cc-integer-literal-type ( -- ty )  Type of the current tk-num token under
\ ILP32 (C99 6.4.4.1).  The original spelling (050) distinguishes decimal
\ from hex/octal and keeps the U/L/LL suffixes.  int and long both hold 31
\ bits, their unsigned kinds 32, and the long long kinds take what is wider:
\   bit 63 set                        unsigned long long
\   an LL suffix, or 2^32 and above   long long, unsigned with a U
\   a U suffix                        unsigned int, unsigned long with an L
\   below 2^31                        int, long with an L
\   2^31 to 2^32-1, decimal           long long
\   2^31 to 2^32-1, hex or octal      unsigned int, unsigned long with an L
\ A leading 0 marks hex and octal.  Range tests use unsigned division, so
\ bit-63-set constants stay correct.
: cc-integer-literal-type
  cc-integer-literal-check
  tok-num @ 2^63 / if, ty-ullong 0 ty-make exit, then,
  cc-literal-long @ 1 > tok-num @ 4294967296 / or if,
    cc-literal-unsigned @ if, ty-ullong else, ty-llong then,
    0 ty-make exit,
  then,
  cc-literal-unsigned @ 0= if,
    tok-num @ 2147483648 / 0= if,
      cc-literal-long @ if, ty-long else, ty-int then,
      0 ty-make exit,
    then,
    tok-str-addr @ c@ [char] 0 <> if,
      ty-llong 0 ty-make exit,
    then,
  then,
  cc-literal-long @ if, ty-ulong else, ty-uint then,
  0 ty-make ;

\ ===========================================================================
\ Struct descriptor accessors.
\ ===========================================================================
\ A struct/union descriptor (allocated via cc-sd-alloc) is a fixed header
\ whose address never changes, plus a separately allocated field table:
\
\   offset  0: total-size (bytes)
\   offset  8: field-count
\   offset 16: aggregate alignment
\   offset 24: is-union flag
\   offset 32: unused
\   offset 40: field-table address (0 until the first field)
\   offset 48: field-table capacity, in records
\
\ Field i's record is at table + i*record-bytes.  A record is 6 cells:
\     +  0: name-addr
\     +  8: name-len
\     + 16: field type (array element type when array-len is nonzero)
\     + 24: field offset (bytes from aggregate base)
\     + 32: aggregate/pointee descriptor, or 0
\     + 40: array length (0 for a scalar)
\
\ The table starts with room
\ for 8 records and doubles when an append needs more, so small structs
\ stay small.  The live table holds fewer than twice the records in use,
\ but each outgrown table stays behind in the bump arena: together they
\ hold 8 + 16 + ... + C records for a final capacity C, under four times
\ the member count.  513 members leave tables of 8, 16, ... 512 and the
\ capped 1023, 2,039 records (about 4x).  The cap
\ is policy, not storage: 1023 members is C99's translation limit for one
\ struct or union (5.2.4.1).

1023 constant cc-sd-field-cap
56 constant cc-sd-header-bytes
8 constant cc-sd-initial-fields

: cc-sd-record-bytes
  48 ;

\ cc-zalloc ( bytes -- addr )  Arena storage cleared to zero, so cells a
\ target adds read as 0 even where the arena reuses mapped memory.
: cc-zalloc
  dup cc-alloc                                   ( bytes addr )
  dup >r swap over +                             ( start end ; R: addr )
  begin, over over < while,
    swap 0 over c! 1+ swap
  repeat,
  drop drop r> ;

\ cc-sd-alloc ( -- desc )  A zeroed header with no field table yet.
: cc-sd-alloc  cc-sd-header-bytes cc-zalloc ;

: cc-sd-total-size      @ ;                            \ ( desc -- size )
: cc-sd-field-count     8 + @ ;                        \ ( desc -- n )
: cc-sd-align           16 + @ ;                       \ ( desc -- align )
: cc-sd-union?          24 + @ ;                       \ ( desc -- flag )
: cc-sd-set-total-size  ! ;                            \ ( v desc -- )
: cc-sd-set-field-count 8 + ! ;                        \ ( v desc -- )
: cc-sd-set-align       16 + ! ;                       \ ( v desc -- )
: cc-sd-set-union       24 + ! ;                       \ ( v desc -- )
: cc-sd-table           40 + @ ;                       \ ( desc -- addr )
: cc-sd-table-cap       48 + @ ;                       \ ( desc -- n )

\ cc-sd-grow ( desc need -- )  Replace the table with a zeroed one holding
\ at least need records (double, at least 8, at most the field cap) and
\ copy the old records across.  The old table stays behind in the arena,
\ so a record address taken before an append to the same descriptor is
\ stale afterwards; callers fetch each record after any such append.
\ cc-sd-table-moved ( old new bytes -- ) lets side tables keyed by record
\ address follow the records (115-cc-native.fth: field qualification).
defer cc-sd-table-moved                           \ 115: cc-nqualified-move
variable cc-sd-grow-desc
: cc-sd-grow
  swap cc-sd-grow-desc !                         ( need )
  cc-sd-grow-desc @ cc-sd-table-cap 2 *          ( need cap )
  dup cc-sd-initial-fields < if, drop cc-sd-initial-fields then,
  begin, over over > while, 2 * repeat,
  nip dup cc-sd-field-cap > if, drop cc-sd-field-cap then,
  dup cc-sd-record-bytes * cc-zalloc             ( cap new )
  cc-sd-grow-desc @ cc-sd-table over             ( cap new old new )
  cc-sd-grow-desc @ cc-sd-table-cap cc-sd-record-bytes *
  begin, dup while,                              ( cap new src dst n )
    >r over c@ over c! 1+ swap 1+ swap r> 1-
  repeat, drop 2drop                             ( cap new )
  cc-sd-grow-desc @ cc-sd-table over
  cc-sd-grow-desc @ cc-sd-table-cap cc-sd-record-bytes * cc-sd-table-moved
  cc-sd-grow-desc @ 40 + !
  cc-sd-grow-desc @ 48 + ! ;

\ cc-sd-field-rec ( desc i -- rec-addr )  Error 50 if record i would exceed
\ the target's member cap; grow the table when i is past its capacity.
: cc-sd-field-rec
  dup 1+ cc-sd-field-cap 50 cc-check-cap
  over cc-sd-table-cap over > 0= if, over over 1+ cc-sd-grow then,
  cc-sd-record-bytes * swap cc-sd-table + ;

\ Field-record accessors / mutators.  Each takes rec-addr on TOS.
: cc-sf-name-addr       @ ;                            \ ( rec -- a )
: cc-sf-name-len         8 + @ ;                       \ ( rec -- u )
: cc-sf-type            16 + @ ;                       \ ( rec -- ty )
: cc-sf-offset          24 + @ ;                       \ ( rec -- off )
: cc-sf-desc            32 + @ ;                       \ ( rec -- desc )
: cc-sf-array-len       40 + @ ;                       \ ( rec -- n )

: cc-sf-set-name-addr   ! ;                            \ ( a rec -- )
: cc-sf-set-name-len     8 + ! ;                       \ ( u rec -- )
: cc-sf-set-type        16 + ! ;                       \ ( ty rec -- )
: cc-sf-set-offset      24 + ! ;                       \ ( off rec -- )
: cc-sf-set-desc        32 + ! ;                       \ ( desc rec -- )
: cc-sf-set-array-len   40 + ! ;                       \ ( n rec -- )

\ A member that is an array of arrays is refused (213): a record has no
\ cell for the inner length.
: cc-sf-set-array-inner ( n rec -- )
  drop if, 213 cc-die then, ;
