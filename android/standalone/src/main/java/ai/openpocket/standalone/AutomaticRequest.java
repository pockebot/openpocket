package ai.openpocket.standalone;

/** Immutable task boundary established before requesting a token or sending text. */
final class AutomaticRequest {
    private final String text;
    private final GoalPlan exact;
    private final QuantityGoal quantity;
    private final boolean useModel;

    private AutomaticRequest(String text, GoalPlan exact, QuantityGoal quantity, boolean useModel) {
        this.text=text;
        this.exact=exact;
        this.quantity=quantity;
        this.useModel=useModel;
    }

    static AutomaticRequest parse(String text,boolean useModel) {
        GoalPlan plan;
        try { plan=GoalPlan.parse(text); }
        catch (IllegalArgumentException rejected) {
            QuantityGoal groups;
            try { groups=QuantityGoal.parse(text); }
            catch (IllegalArgumentException invalid) { throw rejected; }
            if (!useModel) throw new IllegalArgumentException("这类分组增减题需要先选择模型。未发送指令。");
            return new AutomaticRequest(text,null,groups,true);
        }
        if (useModel) GoalModelBinding.requireSupported(plan);
        return new AutomaticRequest(text,plan,null,useModel);
    }

    boolean calculator() { return quantity!=null || exact.math; }

    GoalPlan local() {
        if (useModel) throw new IllegalStateException("No local fallback");
        return exact;
    }

    GoalPlan propose(CloudPlanner client,ModelConfig config,boolean subscription) throws Exception {
        if (!useModel || !text.equals(config.task)) throw new IllegalArgumentException("任务发生变化");
        if (quantity!=null) return quantity.accept(client.requestQuantity(config,subscription));
        return GoalModelBinding.bind(exact,client.request(config,subscription));
    }
}
