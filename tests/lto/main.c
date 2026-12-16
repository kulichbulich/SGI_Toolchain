/* LTO test: k_scale() lives in another translation unit, inside a static
   archive. With working LTO it is inlined into main() and disappears. */
#include <stdio.h>

int k_scale(int x);

int main(void)
{
    int i, s = 0;
    for (i = 0; i < 10; i++)
        s += k_scale(i);
    printf("lto: %d\n", s);
    return 0;
}
