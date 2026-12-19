package ai.openpocket.standalone;

/** Convert untrusted model output to precisely the same bounded local actions. */
final class Suggestion {
    final Commands.Step step;
    final Screen.Item item;
    final String answer;
    private Suggestion(Commands.Step step, Screen.Item item, String answer) {
        this.step=step;
        this.item=item;
        this.answer=answer;
    }

    static String publicLabel(Screen.Item item) {
        if (item.editable || item.label().length()>40 || item.label().contains("\n")
                || Safety.sensitive(item.label())) return "";
        return item.label();
    }

    static Suggestion validate(Screen screen, String type, String field, String value) {
        Safety.requireSafeCommand(value);
        if (type.equals("finish") && field.equals("summary")) return new Suggestion(null,null,value);
        if (type.equals("tap_element") && field.equals("elementId")) {
            Screen.Item item=screen.byId(value);
            String label=publicLabel(item);
            if (item.clickable && !label.isEmpty()) {
                Commands.Step step=new Commands.Step(Commands.Kind.TAP,label);
                // The user must be able to identify this target from the same unique label.
                if (screen.resolve(step,false)==item) return new Suggestion(step,item,null);
            }
        } else if (type.equals("type") && field.equals("text")) {
            Commands.Step step=new Commands.Step(Commands.Kind.TYPE,value);
            return new Suggestion(step,screen.resolve(step,false),null);
        } else if (type.equals("swipe") && field.equals("direction")
                && (value.equals("up") || value.equals("down"))) {
            Commands.Step step=new Commands.Step(value.equals("up")?Commands.Kind.SCROLL_DOWN:Commands.Kind.SCROLL_UP,"");
            return new Suggestion(step,screen.resolve(step,false),null);
        }
        throw new IllegalArgumentException("模型建议不符合允许的动作。");
    }
}
