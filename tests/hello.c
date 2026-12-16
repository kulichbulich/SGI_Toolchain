/* C runtime smoke test: stdio, qsort, libm, 64-bit arithmetic. */
#include <stdio.h>
#include <stdlib.h>
#include <math.h>

static int cmp_int(const void *a, const void *b)
{
    return *(const int *)a - *(const int *)b;
}

int main(void)
{
    int v[5] = { 5, 3, 1, 4, 2 };
    long long big = 1234567890123LL;
    volatile double two = 2.0;

    qsort(v, 5, sizeof v[0], cmp_int);
    printf("c: sqrt2=%.6f sorted=%d%d%d%d%d ll=%lld\n",
           sqrt(two), v[0], v[1], v[2], v[3], v[4], big / 7 % 1000000);
    return 0;
}
