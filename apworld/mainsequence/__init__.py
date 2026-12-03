from worlds.LauncherComponents import Component, Type, components, launch

from .world import MainSequenceWorld as MainSequenceWorld


def run_client(*args: str) -> None:
    from .client import launch as launch_client
    launch(launch_client, name="Main Sequence Client", args=args)


components.append(
    Component(
        "Main Sequence Client",
        func=run_client,
        game_name="Main Sequence",
        component_type=Type.CLIENT,
        supports_uri=True,
    )
)
