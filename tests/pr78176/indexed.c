/* Loops that GCC compiles to the MIPS IV indexed FP loads and stores
 * (lwxc1, ldxc1, swxc1, sdxc1) when they are enabled.
 *
 * Those instructions add base and index in 64 bits, while GCC builds the two
 * halves with 32-bit wrapping arithmetic; with 32-bit pointers the sum can
 * leave the address space and the access dies with SIGBUS (GCC PR
 * target/78176). patches/gcc-16.2.0/14-irix-no-indexed-fp-n32.diff makes
 * -mno-lxc1-sxc1 the default for n32 and o32.
 *
 * scripts/check.sh compiles this at -march=mips4 and counts the instructions:
 * none for n32 and o32 by default, some with -mlxc1-sxc1 and with -mabi=64
 * (64-bit pointers, where the instructions are correct). The program is MIPS
 * IV code: it runs on an R5000/R10000, never on an R4400 (or its emulator).
 */
#include <stdio.h>

#define N 256

float
gather_f(const float *a, const int *idx, int n)
{
    float s = 0.0f;
    int i;
    for (i = 0; i < n; ++i)
        s += a[idx[i]];
    return s;
}

double
gather_d(const double *a, const int *idx, int n)
{
    double s = 0.0;
    int i;
    for (i = 0; i < n; ++i)
        s += a[idx[i]];
    return s;
}

void
scatter_f(float *a, const int *idx, const float *v, int n)
{
    int i;
    for (i = 0; i < n; ++i)
        a[idx[i]] = v[i];
}

void
scatter_d(double *a, const int *idx, const double *v, int n)
{
    int i;
    for (i = 0; i < n; ++i)
        a[idx[i]] = v[i];
}

static float fa[N], fv[N];
static double da[N], dv[N];
static int ix[N];

int
main(void)
{
    volatile int n = N;
    int i;
    for (i = 0; i < N; ++i) {
        ix[i] = (i * 7) % N;          /* a permutation: every index in bounds */
        fv[i] = (float) (i & 7);
        dv[i] = (double) (i & 15);
    }
    scatter_f(fa, ix, fv, n);
    scatter_d(da, ix, dv, n);
    /* sum of (i & 7) and of (i & 15) over 0..255: 896 and 1920 */
    if (gather_f(fa, ix, n) != 896.0f || gather_d(da, ix, n) != 1920.0) {
        puts("indexed: WRONG RESULT");
        return 1;
    }
    puts("indexed: OK");
    return 0;
}
