// C++23 "import std" (the std module needs bits/std.cc intact, patch 21)
// with long double formatting through std::println.
import std;

int main()
{
    std::vector<long double> v{1.5L, 2.25L};
    std::println("import std: {} {}", v[0] + v[1], std::sqrt(v[1]));
}
