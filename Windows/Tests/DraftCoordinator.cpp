#include "../Desktop/DraftCoordinator.h"
#include <cassert>
#include <iostream>

int main() {
    using studio::DraftSnapshot;
    studio::DraftCoordinator queue;
    DraftSnapshot a{1,1,"","expression","2+3"};
    auto first=queue.submit(a);
    assert(first && !queue.submit(a)); // delayed reply + double Enter: one add
    int saved=0;
    assert(!queue.submit(a,false,[&]{++saved;})); // Apply, then Ctrl+S
    auto newer=a; newer.source="2+4";
    auto completion=queue.complete(first->token,newer);
    assert(completion.accepted && completion.submitLatest && saved==0);
    newer.id="returned-id"; // bind the first receipt without overwriting typing
    auto update=queue.submit(newer);
    assert(update && update->draft.id=="returned-id");
    completion=queue.complete(update->token,newer);
    assert(completion.actions.size()==1);
    for(auto& action:completion.actions) action();
    assert(saved==1 && !queue.pending());

    a.editor=2; // intentional new row with an identical value is still an add
    auto equal=queue.submit(a,true);
    assert(equal && equal->draft.id.empty() && equal->draft.source=="2+3");
    completion=queue.complete(equal->token,a);
    assert(completion.accepted && completion.next);
    a.editor=3;
    auto pending=queue.submit(a,false,[&]{++saved;});
    newer=a; newer.source="9";
    completion=queue.complete(pending->token,newer);
    assert(completion.submitLatest);
    auto retry=queue.submit(newer);
    queue.fail(retry->token); // failed validation: no Save and no automatic replay
    assert(saved==1 && !queue.pending());
    auto later=queue.submit(newer);
    auto other=newer; ++other.document;
    assert(!queue.complete(later->token,other).accepted);
    assert(!queue.pending() && saved==1);
    auto old=queue.submit(a);
    queue.cancel();
    auto current=queue.submit(other);
    assert(!queue.complete(old->token,a).accepted && queue.pending());
    assert(queue.complete(current->token,other).accepted);
    std::cout << "Draft submission, delayed typing, Save, failure, duplicate value and document isolation passed\n";
}
