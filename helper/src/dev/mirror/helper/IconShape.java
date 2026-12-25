package dev.mirror.helper;

/** The shape that the phone gives to app icons, as the radius of a square's corners. */
final class IconShape {
    private static final int STEPS = 1_000;
    /** The part of the radius by which a round corner keeps away from the square's corner, on each side. */
    private static final double KEPT = 1 - Math.sqrt(0.5);

    private IconShape() {}

    /** True when the shape covers the point. From 0 to 1, from the upper left corner. */
    interface Shape {
        boolean covers(double x, double y);
    }

    /** In thousandths of the icon's side. Walks from the corner to the middle until the shape begins. */
    static int corner(Shape shape) {
        int step = 0;
        while (step < STEPS / 2 && !shape.covers((step + 0.5) / STEPS, (step + 0.5) / STEPS)) step++;
        long radius = Math.round(step / KEPT);
        // A step is a thousandth, so a circle ends within a few of them.
        return radius >= 490 ? 500 : (int) radius;
    }
}
