// A call whose result holds a class declared only, in an instance of a
// template over it: EventHandler::handleWheelEvent's
// std::pair<HandleUserInputEventResult, OptionSet<EventHandling>> where
// HandleUserInputEventResult is declared only. The pair laid out without
// the class was a few bytes trivial for calls, taken in registers, where
// the function writes 40 bytes to its caller's buffer (Voyager passed
// `this` as the buffer). Refused where the call needs the pair whole, as
// a layout that needs the class; in decltype it is no error.
#include <utility>
class Result;
std::pair<Result, char> handle(int);
struct Holder {
    decltype(handle(1))* pointer;
};
int use()
{
    handle(2);
    return 0;
}
