// C++ runtime smoke test: global constructors, virtual calls, exceptions
// with stack unwinding, iostreams, containers and std::string from libstdc++.
#include <algorithm>
#include <iostream>
#include <map>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

struct Base {
    virtual ~Base() = default;
    virtual int value() const = 0;
};
struct One : Base { int value() const override { return 1; } };
struct Two : Base { int value() const override { return 2; } };

int ctor_ran = 0;
struct Init { Init() { ctor_ran = 42; } } init_object;

// The exception crosses three real frames, runs a destructor in each and
// is rethrown once, so the unwinder must restore every callee-saved
// register ($gp, $s0-$s7, $ra) of every frame correctly.
int dtor_count = 0;
struct Guard {
    ~Guard() { ++dtor_count; }
};

__attribute__((noinline)) int level3(int x)
{
    Guard g;
    if (x > 2)
        throw std::runtime_error("boom");
    return x;
}

__attribute__((noinline)) int level2(int x)
{
    Guard g;
    volatile int keep = x * 3;
    return level3(x) + keep;
}

__attribute__((noinline)) int level1(int x)
{
    Guard g;
    try {
        return level2(x);
    } catch (...) {
        throw;
    }
}

} // namespace

int main()
{
    std::vector<std::unique_ptr<Base>> objs;
    objs.push_back(std::make_unique<One>());
    objs.push_back(std::make_unique<Two>());
    int sum = 0;
    for (const auto &o : objs)
        sum += o->value();

    std::map<std::string, int> m{{"b", 2}, {"a", 1}};
    std::ostringstream os;
    for (const auto &kv : m)
        os << kv.first << kv.second;

    std::string caught = "none";
    try {
        level1(3);
    } catch (const std::exception &e) {
        caught = e.what();
    }

    std::vector<int> s{3, 1, 2};
    std::sort(s.begin(), s.end());

    std::cout << "c++: ctor=" << ctor_ran << " virt=" << sum
              << " map=" << os.str() << " exc=" << caught
              << " dtors=" << dtor_count
              << " sort=" << s[0] << s[1] << s[2]
              << " str=" << std::to_string(123) << std::endl;
    return 0;
}
