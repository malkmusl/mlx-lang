// The class declared only held in a union of a member of the result
// (std::optional's storage): refused as well, naming the union by the
// class it is in.
#include <optional>
class Result;
struct Source {
    std::optional<Result> next();
};
bool more(Source& source)
{
    source.next();
    return true;
}
