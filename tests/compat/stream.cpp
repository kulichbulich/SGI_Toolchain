// Formatted input and output through libstdc++ on IRIX: every istream
// extraction used to crash (ctype<char>::classic_table() was null, patch
// 20), and long double goes through IRIX libc's printf/strtold (patch 15).
// dynamic_cast calls __gxx_dynamic_cast, not MIPSpro libC's __dynamic_cast
// (patch 17). The same source runs on the host to give the expected output.
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>

struct A { virtual ~A() {} };
struct B : A { int v = 7; };

int main()
{
    std::istringstream in("2.5 -17 0.125 word 1e3");
    double d = 0;
    int i = 0;
    long double ld = 0;
    std::string w;
    float f = 0;
    in >> d >> i >> ld >> w >> f;

    B b;
    A *volatile pa = &b;
    B *pb = dynamic_cast<B *>(pa);

    std::ostringstream o;
    o << std::setprecision(20) << 0.1L;
    std::cout << "stream: " << d << ' ' << i << ' ' << ld << ' ' << w << ' '
              << f << ' ' << std::fixed << std::setprecision(3) << 2.5L
              << ' ' << (pb ? pb->v : -1) << ' ' << std::isalpha('x', std::locale())
              << ' ' << o.str() << std::endl;
    return 0;
}
