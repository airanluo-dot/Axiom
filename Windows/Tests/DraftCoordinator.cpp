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
    assert(!queue.submit(a,false,[&](std::string const&){++saved;})); // Apply, then Ctrl+S
    auto newer=a; newer.source="2+4";
    auto completion=queue.complete(first->token,newer);
    assert(completion.accepted && completion.submitLatest && saved==0);
    newer.id="returned-id"; // bind the first receipt without overwriting typing
    auto update=queue.submit(newer);
    assert(update && update->draft.id=="returned-id");
    completion=queue.complete(update->token,newer);
    assert(completion.actions.size()==1);
    completion.performActions("returned-id");
    assert(saved==1 && !queue.pending());

    a.editor=2; // intentional new row with an identical value is still an add
    auto equal=queue.submit(a,true);
    assert(equal && equal->draft.id.empty() && equal->draft.source=="2+3");
    completion=queue.complete(equal->token,a);
    assert(completion.accepted && completion.next);
    a.editor=3;
    auto pending=queue.submit(a,false,[&](std::string const&){++saved;});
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

    // Apply A, queue selection B, then confirm an A-context tool before the
    // delayed Apply reply. Selection is allowed to run first; the tool must
    // still use the identity associated with the confirmed draft.
    DraftSnapshot table{2,8,"table-A","table","sample\n1\n2\n9"};
    std::string editing="table-A", toolTarget;
    auto tableApply=queue.submit(table);
    assert(!queue.submit(table,false,[&](std::string const&){editing="table-B";}));
    assert(!queue.submit(table,false,[&](std::string const& id){toolTarget=id;}));
    auto tableDone=queue.complete(tableApply->token,table);
    tableDone.performActions(editing);
    std::cout << "Queued selection=" << editing << "; A-context tool target=" << toolTarget << std::endl;
    assert(editing=="table-B" && toolTarget=="table-A");

    table.id.clear(); ++table.editor; // New draft gets its target from Apply.
    std::string exportTarget,chartTarget;
    auto addedTable=queue.submit(table);
    assert(!queue.submit(table,false,[&](std::string const&){editing="table-B";}));
    assert(!queue.submit(table,false,[&](std::string const& id){chartTarget=id;}));
    assert(!queue.submit(table,false,[&](std::string const& id){exportTarget=id;}));
    tableDone=queue.complete(addedTable->token,table);
    tableDone.performActions("new-table-receipt");
    assert(chartTarget=="new-table-receipt" && exportTarget==chartTarget);

    // Failure and a new document abandon intentions instead of running them
    // against whichever row happens to be selected after recovery.
    int ran=0;
    auto failed=queue.submit(table,false,[&](std::string const&){++ran;});
    queue.fail(failed->token);
    queue.complete(failed->token,table).performActions("must-not-run");
    auto isolated=queue.submit(table,false,[&](std::string const&){++ran;});
    auto replacement=table; ++replacement.document;
    queue.complete(isolated->token,replacement).performActions("must-not-run");
    assert(ran==0);
    std::cout << "Draft submission, delayed typing, Save, failure, duplicate value, fixed operation targets and document isolation passed\n";
}
