// C++ thread_local on top of the emulated TLS (see tls.c): constructors run
// once per thread on first use, destructors when the thread ends (for main:
// when the program does), and a destructor still finds its object and the
// thread's other thread_local variables intact.  Two bugs broke the latter:
//  * Without __cxa_atexit in libc GCC registered no destructor at all for
//    thread_local variables at namespace scope and static members.
//  * libgcc frees the variables in a pthread key destructor, libstdc++ runs
//    the C++ destructors in another one, and IRIX runs libgcc's first.
// std::call_once and std::async use thread_local inside libstdc++.
#include <cstdio>
#include <future>
#include <mutex>
#include <string>
#include <thread>

static std::mutex lock;
static int failures;

static void check(bool ok, const char *what)
{
    if (!ok) {
        ++failures;
        std::printf("tls-cxx: %s\n", what);
    }
}

thread_local int plain = 11;

template <int Kind> struct Tracked {
    static int ctors, dtors, wrong;
    unsigned magic = 0x5a5a1234;
    int id = 0;
    std::string name = "fresh, and too long for the small string buffer";
    Tracked() { std::lock_guard<std::mutex> g(lock); ++ctors; }
    ~Tracked()
    {
        std::lock_guard<std::mutex> g(lock);
        ++dtors;
        if (magic != 0x5a5a1234 || plain != 100 + id
            || name != "thread " + std::to_string(id) + " has set this string")
            ++wrong;
        magic = 0;
    }
    bool use(int thread)
    {
        bool fresh = id == 0 && name.compare(0, 5, "fresh") == 0;
        id = thread;
        name = "thread " + std::to_string(id) + " has set this string";
        return fresh;
    }
};
template <int Kind> int Tracked<Kind>::ctors;
template <int Kind> int Tracked<Kind>::dtors;
template <int Kind> int Tracked<Kind>::wrong;

thread_local Tracked<0> at_namespace_scope;
struct Class { static inline thread_local Tracked<1> member; };
template <class T> struct Template { static thread_local Tracked<2> member; };
template <class T> thread_local Tracked<2> Template<T>::member;
thread_local Tracked<3> array[2];
static Tracked<4> &in_a_function()
{
    static thread_local Tracked<4> object;
    return object;
}

static void body(int id)
{
    plain = 100 + id;
    check(at_namespace_scope.use(id), "namespace scope: object not fresh");
    check(Class::member.use(id), "static member: object not fresh");
    check(Template<int>::member.use(id), "template member: object not fresh");
    check(array[0].use(id) && array[1].use(id), "array: object not fresh");
    check(in_a_function().use(id), "function scope: object not fresh");
}

// Expect n constructions, d destructions, and no destructor that saw freed or
// overwritten storage.
template <int Kind> static void count(const char *what, int n, int d)
{
    using T = Tracked<Kind>;
    if (T::ctors != n || T::dtors != d || T::wrong) {
        ++failures;
        std::printf("tls-cxx: %s: %d constructed, %d destroyed, %d wrong; "
                    "expected %d, %d, 0\n",
                    what, T::ctors, T::dtors, T::wrong, n, d);
    }
}
static void count_all(int n, int d)
{
    count<0>("namespace scope", n, d);
    count<1>("static member", n, d);
    count<2>("template member", n, d);
    count<3>("array", 2 * n, 2 * d);
    count<4>("function scope", n, d);
}

// Destroyed after main's thread_local objects: prints the verdict.
struct Verdict {
    ~Verdict()
    {
        count_all(21, 21);
        std::printf("tls-cxx: %s\n", failures ? "FAILED" : "ok");
    }
} verdict;

int main()
{
    for (int round = 0; round < 5; ++round) {
        std::thread t[4];
        for (int i = 0; i < 4; ++i)
            t[i] = std::thread(body, 4 * round + i + 1);
        for (auto &x : t)
            x.join();
    }
    count_all(20, 20);
    check(plain == 11, "main's variable was overwritten");

    std::once_flag once;
    int calls = 0;
    std::thread a([&] { std::call_once(once, [&] { ++calls; }); });
    std::thread b([&] { std::call_once(once, [&] { ++calls; }); });
    a.join();
    b.join();
    check(calls == 1, "std::call_once");
    check(std::async(std::launch::async, [] { return plain; }).get() == 11,
          "std::async");

    body(50);
    return 0;
}
