/* Error 100: the dot in 1.5 is parsed as field access on a number.
   Compilation stops before the addition. */
int
main (int argc, char **argv)
{
  double d;
  d = 1.5;
  d = d + d;
  return 0;
}
