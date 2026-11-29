using System;
using System.Net.Mime;
using Jellyfin.Plugin.JellyEnhanced.Configuration;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;

namespace Jellyfin.Plugin.JellyEnhanced.Api
{
    [ApiController]
    [Route("JellyEnhanced")]
    [Produces(MediaTypeNames.Application.Json)]
    public class JellyEnhancedController : ControllerBase
    {
        [HttpGet("Ping")]
        [AllowAnonymous]
        [ProducesResponseType(StatusCodes.Status200OK)]
        public ActionResult<object> Ping()
        {
            return Ok(new
            {
                installed = true,
                version = typeof(Plugin).Assembly.GetName().Version?.ToString() ?? "1.0.0"
            });
        }

        [HttpGet("Config")]
        [Authorize]
        [ProducesResponseType(StatusCodes.Status200OK)]
        public ActionResult<PluginConfiguration> GetConfig()
        {
            var plugin = Plugin.Instance;
            if (plugin == null)
            {
                return NotFound();
            }

            plugin.Configuration.Home?.NormalizeRows();
            return Ok(plugin.Configuration);
        }

        [HttpPost("Config")]
        [Authorize(Policy = "RequiresElevation")]
        [ProducesResponseType(StatusCodes.Status200OK)]
        [ProducesResponseType(StatusCodes.Status400BadRequest)]
        public ActionResult<PluginConfiguration> UpdateConfig([FromBody] PluginConfiguration newConfig)
        {
            var plugin = Plugin.Instance;
            if (plugin == null)
            {
                return NotFound();
            }

            if (newConfig == null)
            {
                return BadRequest("Invalid configuration payload");
            }

            newConfig.Home?.NormalizeRows();
            newConfig.TouchRevision();
            plugin.UpdateConfiguration(newConfig);
            plugin.SaveConfiguration();

            return Ok(plugin.Configuration);
        }
    }
}
