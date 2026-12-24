# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Windows player identity for the launcher-selected loopback issuer."""

import sys

if __name__ == "__main__":
    if sys.argv[1:] == ["--rank-seat"]:
        from rank_seat import main as transfer
        sys.exit(transfer())
    if sys.argv[1:] == ["--squad-studio"]:
        from squad_studio import main as photograph
        sys.exit(photograph())
    if len(sys.argv) != 3 or sys.argv[1] != "--identity":
        sys.exit(2)
    if sys.argv[2] == "restore":
        from studio_shaders import seed_canvas
        seed_canvas()
    from native_identity import main
    sys.exit(main(sys.argv[2]))
