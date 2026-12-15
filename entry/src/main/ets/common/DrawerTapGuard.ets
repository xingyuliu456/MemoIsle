// A horizontal drag can end with a synthetic click before the panel unmounts.
export class DrawerTapGuard {
  private x: number = 0;
  private y: number = 0;
  private moved: boolean = false;
  private until: number = 0;

  public track(event: TouchEvent): void {
    const point = event.touches[0] ?? event.changedTouches[0];
    if (event.type === TouchType.Down && point) {
      this.x = point.windowX;
      this.y = point.windowY;
      this.moved = false;
      this.until = 0;
    } else if (point && (Math.abs(point.windowX - this.x) > 10 || Math.abs(point.windowY - this.y) > 10)) {
      this.moved = true;
    }
    if (this.moved || event.type === TouchType.Cancel) {
      this.block();
    }
  }

  public block(): void {
    this.until = Date.now() + 320;
  }

  public allow(): boolean {
    return Date.now() >= this.until;
  }
}
